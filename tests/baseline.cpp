// Host-side regression check for the original lab, using the LC3Tools API.
#include "interface.h"
#include <iostream>
#include <stdexcept>
#include <string>

struct Console : lc3::utils::IInputter, lc3::utils::IPrinter {
    std::string output, pending;
    unsigned ticks = 0;
    void beginInput() override {}
    void endInput() override {}
    bool hasRemaining() const override { return !pending.empty(); }
    bool getChar(char &ch) override {
        // Separate keys so the original ISR can finish printing each message.
        if (pending.empty() || ++ticks % 1000 != 0) return false;
        ch = pending.front();
        pending.erase(0, 1);
        return true;
    }
    void setColor(lc3::utils::PrintColor) override {}
    void print(const std::string &text) override { output += text; }
    void newline() override { output += '\n'; }
};

void check(bool ok, const char *detail) {
    if (!ok) throw std::runtime_error(detail);
}

int main(int argc, char **argv) try {
    check(argc == 2, "usage: baseline path/to/lab5.obj");
    Console console;
    lc3::sim sim(console, console, 1);
    sim.setIgnorePrivilege(false);
    check(sim.loadObjFile(argv[1]), "could not load lab object");
    check(sim.readPC() == 0x0500 && !(sim.readPSR() & 0x8000), "expected supervisor startup at x0500");
    sim.setRunInstLimit(1000);
    sim.setBreakpoint(0x3000);
    check(sim.run() && sim.readPC() == 0x3000 && sim.readPSR() == 0x8002, "user entry failed");
    check(sim.readMem(0x0180) == 0x1700, "incorrect keyboard vector");
    check(sim.readMem(0xFE00) & 0x4000, "keyboard interrupt disabled");
    sim.removeBreakpoint(0x3000);

    unsigned entries = 0, returns = 0;
    bool correctAddress = true;
    using Event = lc3::core::CallbackType;
    sim.registerCallback(Event::INT_ENTER, [&](Event, lc3::sim &cpu) {
        ++entries;
        correctAddress &= cpu.readPC() == 0x1700;
    });
    sim.registerCallback(Event::INT_EXIT, [&](Event, lc3::sim &) { ++returns; });
    console.pending = "Az9?x";
    sim.setRunInstLimit(200000);
    const bool ran = sim.run();
    std::cout << console.output;
    check(ran && !sim.didExceedInstLimit(), "exception or instruction limit");
    check(correctAddress && entries == 5 && returns == 4, "unexpected interrupt trace");
    size_t pos = 0;
    for (std::string expected : {"Console status input > ", "A\nOperator entered an alphabetic command.",
            "z\nOperator entered an alphabetic command.", "9\nOperator entered a numeric code.",
            "?\nALERT: Input is not a valid command.", "x\n========== Control Console Shutdown Requested",
            "Halting the LC-3"}) {
        pos = console.output.find(expected, pos);
        check(pos != std::string::npos, "missing or out-of-order console output");
        pos += expected.size();
    }
    check(!(sim.readMCR() & 0x8000), "machine still running");
    std::cout << "PASS  Boot, user entry, five keyboard interrupts, four returns and shutdown.\n";
    return 0;
} catch (const std::exception &err) {
    std::cerr << "FAIL  " << err.what() << '\n';
    return 1;
}
