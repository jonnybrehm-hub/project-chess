#!/usr/bin/env python3
"""Counts which moves club players choose in the opening, from the lichess game database (CC0).

Reads PGN on stdin (a monthly dump from https://database.lichess.org piped through `zstd -dc`).
Keeps rated games without bullet whose players' average rating is in the band and counts the
moves of the first plies in every position.

Output on stdout, one line per position:

    <position key>\t<uci>:<count> <uci>:<count> ...

The key is the FEN without move counters, with the en passant square only if a capture is
possible: the same as `ChessPosition.positionKey` in ChessCore. Lines starting with # are notes.
Runs on CI (see .github/workflows/popularity.yml); needs `pip install chess`.
"""
import argparse
import io
import re
import sys
import time
from collections import defaultdict

import chess

COMMENT = re.compile(r"\{[^}]*\}")
MOVE_NUMBER = re.compile(r"^\d+\.+$")
RESULTS = {"1-0", "0-1", "1/2-1/2", "*"}
HEADERS = ("[WhiteElo ", "[BlackElo ", "[TimeControl ", "[Event ")


def wanted(headers, args):
    if "Rated" not in headers.get("Event", ""):
        return False
    try:
        white, black = int(headers["WhiteElo"]), int(headers["BlackElo"])
    except (KeyError, ValueError):
        return False
    if abs(white - black) > 300 or not args.min_rating <= (white + black) / 2 <= args.max_rating:
        return False
    try:
        base, increment = headers.get("TimeControl", "-").split("+")
        estimate = int(base) + 40 * int(increment)
    except ValueError:
        return False
    return estimate >= 180  # blitz, rapid and classical


def count_moves(text, counts, plies):
    board = chess.Board()
    played = 0
    for token in COMMENT.sub(" ", text).split():
        if token in RESULTS:
            break
        if MOVE_NUMBER.match(token):
            continue
        try:
            move = board.parse_san(token.rstrip("!?"))
        except ValueError:
            return
        counts[board.epd(en_passant="xfen") + "|" + move.uci()] += 1
        board.push(move)
        played += 1
        if played >= plies:
            break


def prune(counts):
    for key in [key for key, value in counts.items() if value < 2]:
        del counts[key]


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--games", type=int, default=1_500_000)
    parser.add_argument("--min-rating", type=int, default=1500)
    parser.add_argument("--max-rating", type=int, default=1900)
    parser.add_argument("--plies", type=int, default=18)
    parser.add_argument("--min-position", type=int, default=40)
    parser.add_argument("--min-share", type=float, default=0.01)
    parser.add_argument("--month", default="?")
    args = parser.parse_args()

    counts = defaultdict(int)
    headers = {}
    used = seen = 0
    started = time.time()
    for raw in io.TextIOWrapper(sys.stdin.buffer, encoding="utf-8", errors="replace"):
        line = raw.strip()
        if not line:
            continue
        if line[0] == "[":
            if line.startswith(HEADERS):
                name, _, value = line[1:-1].partition(" ")
                headers[name] = value.strip('"')
            continue
        seen += 1
        if wanted(headers, args):
            count_moves(line, counts, args.plies)
            used += 1
            if used % 250_000 == 0:
                prune(counts)
                rate = used / (time.time() - started)
                print(f"{used} games used of {seen}, {len(counts)} entries, {rate:.0f}/s", file=sys.stderr)
            if used >= args.games:
                break
        headers = {}

    positions = defaultdict(dict)
    for entry, count in counts.items():
        key, uci = entry.rsplit("|", 1)
        positions[key][uci] = count

    lines = []
    for key, moves in positions.items():
        total = sum(moves.values())
        if total < args.min_position:
            continue
        kept = [(uci, c) for uci, c in moves.items() if c >= max(3, args.min_share * total)]
        kept.sort(key=lambda item: -item[1])
        if kept:
            lines.append(key + "\t" + " ".join(f"{uci}:{c}" for uci, c in kept))
    lines.sort()

    print(f"# Move popularity from the lichess database {args.month} (CC0), https://database.lichess.org")
    print(f"# {used} rated games, average rating {args.min_rating}-{args.max_rating}, no bullet, first {args.plies} plies")
    print("\n".join(lines))
    print(f"{len(lines)} positions from {used} games", file=sys.stderr)


if __name__ == "__main__":
    main()
