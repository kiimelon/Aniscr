"""Fixed BASELINE-001 standard timing and separate recovered diagnostic cases."""
STANDARD_MEDIA = ("M01", "M03", "M04", "M05", "M07", "M09")
PLAYERS = ("Aniscr", "IINA")
MODES = ("no", "videotoolbox")
INTERVAL_S = 1
DURATION_S = 60
STEADY_FIRST_SAMPLE = 6
REPETITIONS = 3
PROTOCOL_VERSION = "WO-BENCH-002/BASELINE-001-short-v1"


def runs():
    items = []
    for repetition in range(1, REPETITIONS + 1):
        for index, media in enumerate(STANDARD_MEDIA):
            modes = MODES if (index + repetition) % 2 else MODES[::-1]
            for mode in modes:
                players = PLAYERS if (index + repetition + MODES.index(mode)) % 2 else PLAYERS[::-1]
                for player in players:
                    items.append({"type": "standard", "media": media, "mode": mode, "player": player,
                                  "repetition": repetition, "duration": DURATION_S, "start": 0})
    return items


def diagnostics():
    # Original result inventory, BASELINE-001 results.json. One 60 s track switch,
    # three TrueHD runs, and three on/off pairs each for ASS and PGS.
    recipes = []
    for repetition in range(1, 4):
        recipes.append({"case": "TrueHD", "media": "M12", "aid": 1, "repetition": repetition})
    recipes.append({"case": "Audio track switch", "media": "M12", "aid": 1,
                    "switches": [(20, 2), (40, 1)], "repetition": 1})
    for name, media, sid, start in (("ASS", "M13", 1, 4.616), ("PGS", "M12", 2, 0)):
        for repetition in range(1, 4):
            for active in ((False, True) if repetition % 2 else (True, False)):
                recipes.append({"case": name + (" on" if active else " off"), "media": media,
                                "sid": sid if active else None, "start": start, "repetition": repetition})
    return [
        {"type": "diagnostic", "mode": "videotoolbox", "duration": 60, "start": 0,
         **recipe, "player": player}
        for index, recipe in enumerate(recipes)
        for player in (PLAYERS if index % 2 == 0 else PLAYERS[::-1])
    ]
