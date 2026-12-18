#ifndef STOCKFISH_BRIDGE_H
#define STOCKFISH_BRIDGE_H

#ifdef __cplusplus
extern "C" {
#endif

/// Receives one line of engine output (without the trailing newline).
/// Called on an engine thread.
typedef void (*sf_output_callback)(const char *_Nullable line, void *_Nullable context);

/// Starts Stockfish's UCI loop on its own thread. Only the first call has an effect:
/// Stockfish uses process-wide state, so there is exactly one engine per process.
void sf_start(sf_output_callback _Nonnull callback, void *_Nullable context);

/// Sends one UCI command (without newline) to the engine.
void sf_send(const char *_Nonnull command);

#ifdef __cplusplus
}
#endif

#endif
