#include <iostream>
#include <fstream>
#include <string>
#include "xsk/stdinc.hpp"
#include "xsk/gsc/context.hpp"
#include "xsk/gsc/engine/iw5_pc.hpp"

int main()
{
    try
    {
        xsk::gsc::iw5_pc::context ctx(xsk::gsc::instance::server, xsk::gsc::system::pc32);
        std::ofstream out("token_dump.txt");
        for (xsk::u32 id = 1; id < 40000; id++)
        {
            try
            {
                auto name = ctx.token_name(id);
                if (!name.empty() && name.rfind("_id_", 0) != 0)
                    out << id << "\t" << name << "\n";
            }
            catch (...) {}
        }
        out.close();
        std::cout << "done\n";
    }
    catch (std::exception const& e) { std::cout << "ERR " << e.what() << "\n"; }
    return 0;
}
