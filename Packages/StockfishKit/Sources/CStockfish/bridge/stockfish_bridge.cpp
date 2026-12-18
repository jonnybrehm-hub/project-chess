// Replaces Stockfish's main.cpp: runs the unmodified UCI loop on a background
// thread and connects std::cin / std::cout to in-memory buffers.

#include "stockfish_bridge.h"

#include <pthread.h>

#include <atomic>
#include <condition_variable>
#include <deque>
#include <iostream>
#include <memory>
#include <mutex>
#include <streambuf>
#include <string>
#include <utility>

#include "../Stockfish/src/attacks.h"
#include "../Stockfish/src/misc.h"
#include "../Stockfish/src/position.h"
#include "../Stockfish/src/tune.h"
#include "../Stockfish/src/uci.h"

namespace {

/// std::cin replacement: blocks until a command line is available.
class InputBuffer: public std::streambuf {
   public:
    void push(std::string line) {
        {
            std::lock_guard<std::mutex> lock(mutex_);
            lines_.push_back(std::move(line) + "\n");
        }
        ready_.notify_one();
    }

   protected:
    int_type underflow() override {
        if (gptr() < egptr())
            return traits_type::to_int_type(*gptr());

        std::unique_lock<std::mutex> lock(mutex_);
        ready_.wait(lock, [this] { return !lines_.empty(); });
        current_ = std::move(lines_.front());
        lines_.pop_front();
        setg(current_.data(), current_.data(), current_.data() + current_.size());
        return traits_type::to_int_type(*gptr());
    }

   private:
    std::mutex              mutex_;
    std::condition_variable ready_;
    std::deque<std::string> lines_;
    std::string             current_;
};

/// std::cout replacement: forwards complete lines to the callback.
/// Stockfish serialises its own output (sync_cout), so no extra locking is needed.
class OutputBuffer: public std::streambuf {
   public:
    OutputBuffer(sf_output_callback callback, void* context) :
        callback_(callback),
        context_(context) {}

   protected:
    int_type overflow(int_type ch) override {
        if (traits_type::eq_int_type(ch, traits_type::eof()))
            return traits_type::not_eof(ch);
        put(traits_type::to_char_type(ch));
        return ch;
    }

    std::streamsize xsputn(const char* s, std::streamsize n) override {
        for (std::streamsize i = 0; i < n; ++i)
            put(s[i]);
        return n;
    }

    int sync() override { return 0; }

   private:
    void put(char c) {
        if (c == '\n')
        {
            callback_(line_.c_str(), context_);
            line_.clear();
        }
        else
            line_.push_back(c);
    }

    sf_output_callback callback_;
    void*              context_;
    std::string        line_;
};

std::atomic<bool> started{false};
InputBuffer*      input  = nullptr;
OutputBuffer*     output = nullptr;

void* run_uci_loop(void*) {
    using namespace Stockfish;

    Attacks::init();
    Position::init();

    static char  arg0[] = "stockfish";
    static char* argv[] = {arg0, nullptr};
    auto         cli    = CommandLine(1, argv);
    auto         uci    = std::make_unique<UCIEngine>(std::move(cli));

    Tune::init(uci->engine_options());
    uci->loop();
    return nullptr;
}

}  // namespace

extern "C" void sf_start(sf_output_callback callback, void* context) {
    if (started.exchange(true))
        return;

    input  = new InputBuffer();
    output = new OutputBuffer(callback, context);
    std::cin.rdbuf(input);
    std::cout.rdbuf(output);

    // Same stack size Stockfish uses for its own threads on Apple platforms;
    // the default for secondary threads on iOS (512 KB) is too small.
    pthread_attr_t attr;
    pthread_attr_init(&attr);
    pthread_attr_setstacksize(&attr, 8 * 1024 * 1024);
    pthread_t thread;
    pthread_create(&thread, &attr, run_uci_loop, nullptr);
    pthread_attr_destroy(&attr);
    pthread_detach(thread);
}

extern "C" void sf_send(const char* command) {
    if (input)
        input->push(command);
}
