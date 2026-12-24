// hotload.cpp - TeknoGSC: compile a .gsc source to (stack, code) in memory with xensik's gsc-tool
// (xsk-gsc, IW5 PC/server). Exposes a plain C ABI so the C loader (hook_core.h) can call it.
// Drop custom_scripts\<engine-name>.gsc next to the server: on first fetch the loader compiles
// it and caches the result as <engine-name> + .code, exactly as pack_gsc.py would have produced.
#include <windows.h>
#include <string>
#include <vector>
#include <filesystem>
#include <fstream>
#include <cstring>
#include <cstdio>
#include <memory>
#include <unordered_set>
#include <algorithm>

#include "xsk/stdinc.hpp"
#include "xsk/gsc/context.hpp"
#include "xsk/gsc/engine/iw5_pc.hpp"
#include "xsk/utils/file.hpp"
#include "xsk/utils/zlib.hpp"

namespace fs = std::filesystem;
namespace gsc = xsk::gsc;

static fs::path g_workdir;   // where stock .gscbin includes live (custom_scripts\stock)
static bool     g_ready = false;

// include lookup, in order: <custom_scripts>/<name> (other custom .gsc sources live there),
// then <custom_scripts>/stock/<tokenid>.gscbin, then <custom_scripts>/stock/<name>.gscbin.
// The compiler asks for "<name>.gsc" first (load_include) and falls back to the .gscbin itself.
// storage whose pointers were handed to the compiler; drained when the next compile starts
static std::vector<std::shared_ptr<std::vector<xsk::u8>>> g_gscbinKeepAlive;

static gsc::context::fs_callback make_fs_read(fs::path const& customDir, fs::path const& stockDir)
{
    // capture by VALUE + shared_ptr for the gscbin bytecode: the callback outlives this call
    // (ctx->init keeps it) - the old [&] capture plus `new std::vector` leaked one vector per
    // stock-include read and dangled if the caller's paths went out of scope (hardening R4).
    auto dirs = std::make_shared<std::pair<fs::path, fs::path>>(customDir, stockDir);
    return [dirs](gsc::context const* ctx, std::string const& name) -> std::pair<gsc::buffer, std::vector<xsk::u8>>
    {
        auto const& customDir = dirs->first;
        auto const& stockDir = dirs->second;
        auto const rel = fs::path{ name }.replace_extension("").generic_string();   // "maps/mp/_utility"
        std::vector<fs::path> candidates;
        candidates.push_back(customDir / fs::path{ rel + ".gsc" });
        auto id = ctx->token_id(rel);
        if (id > 0) candidates.push_back(stockDir / fs::path{ std::to_string(id) + ".gscbin" });
        candidates.push_back(stockDir / fs::path{ rel + ".gscbin" });
        candidates.push_back(stockDir / fs::path{ rel + ".gsh" });

        fs::path path;
        for (auto const& c : candidates) if (fs::exists(c)) { path = c; break; }

        if (path.empty())
            throw std::runtime_error("include not found: " + name);

        auto data = xsk::utils::file::read(path);
        auto const ext = path.extension().string();

        if (ext == ".gsc" || ext == ".gsh")
            return { gsc::buffer{}, std::move(data) };

        gsc::asset s;
        s.deserialize(data);
        auto stk = xsk::utils::zlib::decompress(s.buffer, s.length);
        auto owned = std::make_shared<std::vector<xsk::u8>>(std::move(s.bytecode));
        gsc::buffer buf{ owned->data(), owned->size() };
        // keep the storage alive as long as the compiler may hold the pointer; freed on the next
        // HotSourceHash/HotCompile call (the context that used it is gone by then)
        g_gscbinKeepAlive.push_back(std::move(owned));
        return { buf, stk };
    };
}

// Build a stack map (what DB_ReadRawFile delivers) from the assembler output.
// gsc-tool's asset format is "GSC\0 | u32 clen | u32 len | u32 blen | zlib(stack) | code": we
// need the raw stack, so we serialize to that format and unpack it again (one place, one truth).
static bool unpack_asset(std::vector<xsk::u8> const& bin, std::vector<xsk::u8>& stack, std::vector<xsk::u8>& code)
{
    size_t n = 0; while (n < bin.size() && bin[n]) n++; if (n >= bin.size()) return false;
    size_t p = n + 1; if (p + 12 > bin.size()) return false;
    auto rd32 = [&](size_t o) -> xsk::u32 { xsk::u32 v; std::memcpy(&v, bin.data() + o, 4); return v; };
    xsk::u32 clen = rd32(p), len = rd32(p + 4), blen = rd32(p + 8); p += 12;
    if (p + clen + blen > bin.size()) return false;
    stack = xsk::utils::zlib::decompress(std::vector<xsk::u8>(bin.begin() + p, bin.begin() + p + clen), len); p += clen;
    code.assign(bin.begin() + p, bin.begin() + p + blen);
    return true;
}

// One context for token lookups (the IW5 PC token table, ~31k names). Created once.
static gsc::iw5_pc::context* TokenCtx()
{
    static gsc::iw5_pc::context* ctx = nullptr;
    if (!ctx) ctx = new gsc::iw5_pc::context(gsc::instance::server, gsc::system::pc32);
    return ctx;
}

// ---- hardening R4: content digest of a source + its include closure ---------------------------
// FNV-1a 64 over: a salt (bump on any compiler/loader change), then the source bytes, then for
// every resolved #include/#inline: its resolved path + content bytes. Custom .gsc/.gsh includes
// are recursed (visited set guards cycles); stock .gscbin includes hash path+size+mtime (their
// content is constant per game install). Returns 0 when the closure cannot be resolved (the
// compile will fail anyway, so there is nothing to cache).
#define HOTCACHE_SALT "tekno-gsc-tool-1.6.2.364-iw5pc-loader-r4"
static void HashBytes(unsigned long long& h, const void* p, size_t n)
{
    const unsigned char* b = (const unsigned char*)p;
    for (size_t i = 0; i < n; i++) { h ^= b[i]; h *= 1099511628211ULL; }
}
static void HashStr(unsigned long long& h, std::string const& s) { HashBytes(h, s.data(), s.size()); HashBytes(h, "\0", 1); }
static bool ReadFileBytes(fs::path const& p, std::vector<char>& out)
{
    std::error_code ec;
    auto sz = fs::file_size(p, ec); if (ec) return false;
    std::ifstream f(p, std::ios::binary); if (!f) return false;
    out.resize((size_t)sz);
    f.read(out.data(), (std::streamsize)sz);
    return (size_t)f.gcount() == (size_t)sz;
}
static int HashSourceTree(fs::path const& srcPath, fs::path const& customDir, fs::path const& stockDir,
                          unsigned long long& h, std::unordered_set<std::string>& visited, int depth)
{
    if (depth > 12) return 0;
    std::vector<char> data;
    if (!ReadFileBytes(srcPath, data)) return 0;
    HashStr(h, fs::path{ srcPath }.generic_string());
    HashBytes(h, data.data(), data.size());
    // scan #include / #inline lines (the preprocessor resolves them against custom\ then stock\)
    // GSC comments are stripped first: "#include" MENTIONED in a comment (bots_grenade/chat/
    // killstreak headers all had "No #include in bots.gsc is needed") made the scanner see a
    // phantom include that never resolves, HotSourceHash returned 0, and those scripts
    // recompiled on EVERY map load (compile churn -> script-variable pool churn).
    std::string text(data.data(), data.size());
    std::string scan;
    scan.reserve(text.size());
    {
        bool line_comment = false, block_comment = false; char q = 0;
        for (size_t k = 0; k < text.size(); ++k)
        {
            char c = text[k], n = (k + 1 < text.size()) ? text[k + 1] : '\0';
            if (q) { scan += c; if (c == '\\' && n) { scan += n; ++k; } else if (c == q) q = 0; continue; }
            if (line_comment) { if (c == '\n') { line_comment = false; scan += c; } continue; }
            if (block_comment) { if (c == '*' && n == '/') { block_comment = false; ++k; } continue; }
            if (c == '/' && n == '/') { line_comment = true; ++k; continue; }
            if (c == '/' && n == '*') { block_comment = true; ++k; continue; }
            if (c == '"' || c == '\'') q = c;
            scan += c;
        }
    }
    size_t pos = 0;
    while ((pos = scan.find('#', pos)) != std::string::npos)
    {
        pos++;
        size_t lineEnd = scan.find('\n', pos);
        if (lineEnd == std::string::npos) lineEnd = scan.size();
        std::string line = scan.substr(pos, lineEnd - pos);
        pos = lineEnd;
        size_t k = 0; while (k < line.size() && (line[k] == ' ' || line[k] == '\t')) k++;
        size_t w0 = k;
        while (k < line.size() && (isalnum((unsigned char)line[k]) || line[k] == '_')) k++;
        std::string word = line.substr(w0, k - w0);
        if (word != "include" && word != "inline") continue;
        while (k < line.size() && (line[k] == ' ' || line[k] == '\t')) k++;
        size_t p0 = k;
        while (k < line.size() && (isalnum((unsigned char)line[k]) || line[k] == '_' || line[k] == '\\' || line[k] == '/' || line[k] == ':')) k++;
        if (k == p0) continue;
        std::string incPath = line.substr(p0, k - p0);
        std::string rel = incPath;
        std::replace(rel.begin(), rel.end(), '\\', '/');
        std::string relKey = rel;
        std::transform(relKey.begin(), relKey.end(), relKey.begin(), [](unsigned char c) { return (char)tolower(c); });
        if (!visited.insert(relKey).second) continue;
        // resolve exactly like make_fs_read: custom/rel.gsc, stock/<tokenid>.gscbin, stock/rel.gscbin, stock/rel.gsh
        fs::path found;
        std::vector<fs::path> cand;
        cand.push_back(customDir / fs::path{ rel + ".gsc" });
        try
        {
            auto id = TokenCtx()->token_id(rel);
            if (id > 0) cand.push_back(stockDir / fs::path{ std::to_string(id) + ".gscbin" });
        }
        catch (...) {}
        cand.push_back(stockDir / fs::path{ rel + ".gscbin" });
        cand.push_back(stockDir / fs::path{ rel + ".gsh" });
        for (auto const& c : cand) { std::error_code ec; if (fs::exists(c, ec)) { found = c; break; } }
        if (found.empty()) return 0;   // unresolved include: compile will fail; hash cannot be trusted
        std::error_code ec;
        auto ext = found.extension().string();
        std::transform(ext.begin(), ext.end(), ext.begin(), [](unsigned char c) { return (char)tolower(c); });
        if (ext == ".gsc" || ext == ".gsh")
        {
            if (!HashSourceTree(found, customDir, stockDir, h, visited, depth + 1)) return 0;
        }
        else
        {
            // stock gscbin: path + size + mtime (content is install-constant)
            HashStr(h, found.generic_string());
            auto sz = fs::file_size(found, ec); if (ec) return 0;
            auto t = fs::last_write_time(found, ec); if (ec) return 0;
            auto tcount = t.time_since_epoch().count();
            HashBytes(h, &sz, sizeof(sz)); HashBytes(h, &tcount, sizeof(tcount));
        }
    }
    return 1;
}

extern "C" int HotSourceHash(const char* gscPath, const char* workdir, unsigned long long* outHash)
{
    if (!gscPath || !workdir || !outHash) return 0;
    try
    {
        fs::path stockDir{ workdir }, customDir = stockDir.parent_path();
        // free the previous compile's include storage before a new walk/compile
        g_gscbinKeepAlive.clear();
        unsigned long long h = 1469598103934665603ULL;
        HashStr(h, HOTCACHE_SALT);
        std::unordered_set<std::string> visited;
        if (!HashSourceTree(fs::path{ gscPath }, customDir, stockDir, h, visited, 0)) return 0;
        *outHash = h;
        return 1;
    }
    catch (...) { return 0; }
}

// The engine asks for stock scripts by their token id, passed as a decimal string ("987" =
// maps/mp/gametypes/_globallogic). Translate it to the engine path so custom_scripts/<path>.gsc
// can override it. Returns 0 when the id is unknown.
extern "C" int HotTokenName(unsigned long id, char* out, int outLen)
{
    try
    {
        if (!out || outLen <= 0) return 0;
        out[0] = 0;
        auto name = TokenCtx()->token_name(static_cast<xsk::u32>(id));
        if (name.empty() || name.starts_with("_id_")) return 0;   // unknown id: token_name returns "_id_XXXX"
        strncpy(out, name.c_str(), outLen - 1); out[outLen - 1] = 0;
        return 1;
    }
    catch (...) { return 0; }
}


// iw5bw-port: sidecar for loader-side far-call linking. The engine's deferred resolver
// (0x4d6800) fails on pairs whose function record the stack parse missed; we link our own
// inter-file calls ourselves: for each far-call site we know the exact operand offset (from
// the xsk disassembly) and the target function's offset within its own code blob. The C side
// patches the live blocks once every script is built.
extern "C" int HotDisasmSEH(void* ctxp, const unsigned char* code, unsigned long codeLen,
                            const unsigned char* stack, unsigned long stackLen, void** out);

extern "C" int HotWriteSidecar(const char* sidecarPath, const unsigned char* code, unsigned long codeLen,
                               const unsigned char* stack, unsigned long stackLen)
{
    if (!sidecarPath || !code || !stack) return 0;
    try
    {
        auto ctx = std::make_unique<gsc::iw5_pc::context>(gsc::instance::server, gsc::system::pc32);
        ctx->init(gsc::build::prod, {}, {});
        void* asmp = nullptr;
        if (!HotDisasmSEH(ctx.get(), code, codeLen, stack, stackLen, &asmp))
        {
            return -1; // the caller logs the failure
            return -1;
        }
        std::unique_ptr<gsc::assembly> asm2((gsc::assembly*)asmp);
        FILE* f = fopen(sidecarPath, "w");
        if (!f) return 0;
        int impN = 0;
        for (auto const& func : asm2->functions)
        {
            fprintf(f, "F %llu %s\n", (unsigned long long)func->index, func->name.c_str());
            for (auto const& inst : func->instructions)
            {
                xsk::u8 siteOp = (inst->index < codeLen) ? code[inst->index] : 0;
                if (siteOp >= 0x28 && siteOp <= 0x2E && inst->data.size() >= 2)
                {
                    // data[0] = the script path, data[1] = the func name; the operand starts
                    // one byte after the opcode byte (inst->index points at the opcode).
                    fprintf(f, "I %llu %s %s\n", (unsigned long long)(inst->index + 1),
                            inst->data[0].c_str(), inst->data[1].c_str());
                    impN++;
                }
            }
        }
        fclose(f);
        return impN;
    }
    catch (...) { return 0; }
}

extern "C" int HotCompile(const char* gscPath, const char* workdir, int noTokenSlots,
                          unsigned char** outStack, unsigned long* outStackLen,
                          unsigned char** outCode, unsigned long* outCodeLen, char* err, int errLen)
{
    *outStack = NULL; *outCode = NULL; *outStackLen = 0; *outCodeLen = 0;
    if (err && errLen > 0) err[0] = 0;

    try
    {
        // the previous compile's context (and its include storage) is gone by now
        g_gscbinKeepAlive.clear();
        auto ctx = std::make_unique<gsc::iw5_pc::context>(gsc::instance::server, gsc::system::pc32);
        ctx->set_no_token_slots(noTokenSlots != 0);
        // workdir = <custom_scripts>/stock ; custom .gsc sources sit one level up
        fs::path stockDir{ workdir }, customDir = stockDir.parent_path();
        ctx->init(gsc::build::prod, make_fs_read(customDir, stockDir), {});

        auto data = xsk::utils::file::read(fs::path{ gscPath });
        auto asm_ = ctx->compiler().compile(std::string{ gscPath }, data);
        auto [code, stack, files] = ctx->assembler().assemble(*asm_);

        // serialize -> asset, then unpack the raw stack (the engine wants the uncompressed map)
        gsc::asset a; a.name = "GSC";
        a.bytecode.assign(code.data, code.data + code.size);
        a.length = static_cast<xsk::u32>(stack.size);
        a.buffer = xsk::utils::zlib::compress(std::vector<xsk::u8>(stack.data, stack.data + stack.size));
        a.compressed_length = static_cast<xsk::u32>(a.buffer.size());
        a.bytecode_length = static_cast<xsk::u32>(a.bytecode.size());
        auto bin = a.serialize();

        std::vector<xsk::u8> rawStack, rawCode;
        if (!unpack_asset(bin, rawStack, rawCode)) { if (err) _snprintf(err, errLen, "unpack failed"); return 0; }

        *outStack = (unsigned char*)HeapAlloc(GetProcessHeap(), 0, rawStack.size() ? rawStack.size() : 1);
        *outCode  = (unsigned char*)HeapAlloc(GetProcessHeap(), 0, rawCode.size() ? rawCode.size() : 1);
        memcpy(*outStack, rawStack.data(), rawStack.size());
        memcpy(*outCode, rawCode.data(), rawCode.size());
        *outStackLen = (unsigned long)rawStack.size();
        *outCodeLen = (unsigned long)rawCode.size();
        return 1;
    }
    catch (std::exception const& e)
    {
        if (err) _snprintf(err, errLen, "%s", e.what());
        return 0;
    }
    catch (...)
    {
        if (err) _snprintf(err, errLen, "unknown compiler error");
        return 0;
    }
}
