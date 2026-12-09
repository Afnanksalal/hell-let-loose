"""Stepped (on twos, 12 fps) animations shared by every age rig.

Keys are [frame, rotation_deg, [dx, dy], scale] and hold until the next key.
Positive rotation is clockwise on screen (y down). A limb hangs straight down at
rotation 0, so raising the screen-right arm outward is negative, the
screen-left arm positive. Every key frame is even (twos); big moves get an
anticipation key, a smear frame and a held pose.
"""
from __future__ import annotations


def K(f, r=0, dx=0, dy=0, s=1.0):
    return [f, r, [dx, dy], s]


def all_anims(split: bool) -> dict:
    def up(side, limb):
        return f"{limb}_upper_{side}" if split else f"{limb}_{side}"

    def lo(side, limb):
        return f"{limb}_lower_{side}" if split else None

    def put(keys, bone, seq):
        if bone:
            keys[bone] = seq

    A = {}

    # idle: breathe, held, blink near the end
    k = {}
    put(k, "torso", [K(0), K(8, 0, 0, 2, 1.0), K(16, 0, 0, 0)])
    put(k, "head", [K(0), K(8, 2, 0, 2), K(16, 0)])
    put(k, up("l", "arm"), [K(0, 4), K(8, 6), K(16, 4)])
    put(k, up("r", "arm"), [K(0, -4), K(8, -6), K(16, -4)])
    A["idle"] = {"fps": 12, "loop": True, "length": 24, "keys": k,
                 "swaps": {"eyes": [[0, "open"], [20, "blink"], [22, "open"]], "mouth": [[0, "closed"]]}}

    # walk: 16-frame cycle, contact / passing poses held two frames each
    k = {}
    put(k, "hips", [K(0, 0, 0, 0), K(4, 0, 0, -8), K(8, 0, 0, 0), K(12, 0, 0, -8)])
    put(k, "torso", [K(0, 3), K(8, -3)])
    put(k, "head", [K(0, -2), K(8, 2)])
    put(k, up("l", "leg"), [K(0, 20), K(4, 0), K(8, -20), K(12, 0)])
    put(k, up("r", "leg"), [K(0, -20), K(4, 0), K(8, 20), K(12, 0)])
    put(k, lo("l", "leg"), [K(0, 0), K(4, -10), K(8, 0), K(12, 0)])
    put(k, lo("r", "leg"), [K(0, 0), K(4, 0), K(8, 0), K(12, -10)])
    put(k, up("l", "arm"), [K(0, -18), K(8, 18)])
    put(k, up("r", "arm"), [K(0, -18), K(8, 18)])
    A["walk"] = {"fps": 12, "loop": True, "length": 16, "keys": k, "events": [[0, "step"], [8, "step"]],
                 "swaps": {"mouth": [[0, "closed"]], "hand_l": [[0, "open"]], "hand_r": [[0, "open"]]}}

    # interact: anticipation (lean back), reach, hold, settle
    k = {}
    put(k, "torso", [K(0), K(2, -4), K(6, 8, 6, 0), K(14, 0)])
    put(k, "head", [K(0), K(2, -6), K(6, 6), K(14, 0)])
    put(k, up("r", "arm"), [K(0), K(2, 20), K(6, -75), K(14, -10)])
    put(k, lo("r", "arm"), [K(0), K(6, -10), K(14, 0)])
    A["interact"] = {"fps": 12, "loop": False, "length": 18, "keys": k, "events": [[6, "interact"]],
                     "swaps": {"hand_r": [[0, "open"], [6, "point"], [14, "open"]], "mouth": [[0, "closed"], [6, "o"], [14, "closed"]],
                               "eyes": [[0, "open"]], "brows": [[0, "neutral"], [6, "raised"], [14, "neutral"]]}}

    # sneak: crouched, tip-toe steps, sideways glance
    k = {}
    put(k, "hips", [K(0, 0, 0, 14), K(6, 0, 4, 10), K(12, 0, 8, 14), K(18, 0, 4, 10)])
    put(k, "torso", [K(0, 10)])
    put(k, "head", [K(0, -6, 0, 4), K(12, 4, 0, 4)])
    put(k, up("l", "leg"), [K(0, 12), K(6, -6), K(12, -12), K(18, 6)])
    put(k, up("r", "leg"), [K(0, -12), K(6, 6), K(12, 12), K(18, -6)])
    put(k, up("l", "arm"), [K(0, 40), K(12, 30)])
    put(k, up("r", "arm"), [K(0, -40), K(12, -30)])
    put(k, lo("l", "arm"), [K(0, -50)])
    put(k, lo("r", "arm"), [K(0, 50)])
    A["sneak"] = {"fps": 12, "loop": True, "length": 24, "keys": k, "events": [[0, "step"], [12, "step"]],
                  "swaps": {"eyes": [[0, "narrow"]], "brows": [[0, "angry"]], "mouth": [[0, "closed"]],
                            "hand_l": [[0, "open"]], "hand_r": [[0, "point"]]}}

    # alert: squash, pop up, held startle
    k = {}
    put(k, "hips", [K(0, 0, 0, 8), K(2, 0, 0, -30), K(6, 0, 0, 0)])
    put(k, "torso", [K(0, 0, 0, 0, 0.95), K(2, 0, 0, 0, 1.05), K(6, 0, 0, 0, 1.0)])
    put(k, "head", [K(0, 0, 0, 4), K(2, -4, 0, -10), K(6, 0, 0, -4)])
    put(k, up("l", "arm"), [K(0, 10), K(2, 120), K(6, 60)])
    put(k, up("r", "arm"), [K(0, -10), K(2, -120), K(6, -60)])
    A["alert"] = {"fps": 12, "loop": False, "length": 16, "keys": k, "events": [[2, "fx:sneak_exclamation"]],
                  "swaps": {"eyes": [[0, "blink"], [2, "wide"]], "brows": [[0, "raised"]], "mouth": [[0, "closed"], [2, "o"]],
                            "hand_l": [[2, "open"]], "hand_r": [[2, "open"]]}}

    # battle_idle: guard up, bouncy hold on twos
    def guard(k):
        put(k, up("l", "arm"), [K(0, -35), K(4, -31), K(8, -35), K(12, -31)])
        put(k, up("r", "arm"), [K(0, 35), K(4, 31), K(8, 35), K(12, 31)])
        put(k, lo("l", "arm"), [K(0, -110)])
        put(k, lo("r", "arm"), [K(0, 110)])
    k = {}
    put(k, "hips", [K(0, 0, 0, 0), K(4, 0, 0, 6), K(8, 0, 0, 0), K(12, 0, 0, 6)])
    put(k, "torso", [K(0, 4)])
    put(k, "head", [K(0, 2, 0, 0), K(4, 2, 0, 3)])
    guard(k)
    A["battle_idle"] = {"fps": 12, "loop": True, "length": 16, "keys": k,
                        "swaps": {"eyes": [[0, "open"]], "brows": [[0, "angry"]], "mouth": [[0, "closed"]],
                                  "hand_l": [[0, "fist"]], "hand_r": [[0, "fist"]]}}

    # attack: anticipation wind-up, smear frame, extended hold, recover
    r_arm = up("r", "arm")
    k = {}
    put(k, "hips", [K(0), K(2, 0, -10, 4), K(6, 0, 18, 0), K(14, 0)])
    put(k, "torso", [K(0, 4), K(2, -14), K(6, 14), K(10, 10), K(14, 4)])
    put(k, "head", [K(0), K(2, -8), K(6, 6), K(14, 0)])
    put(k, r_arm, [K(0, -50), K(2, 30), K(6, -95, 0, 0, 0.01), K(8, -95), K(14, -50)])
    put(k, lo("r", "arm"), [K(0, 110), K(2, 90), K(8, 0), K(14, 110)])
    put(k, up("l", "arm"), [K(0, 50), K(6, 70), K(14, 50)])
    put(k, lo("l", "arm"), [K(0, -110)])
    A["attack"] = {"fps": 12, "loop": False, "length": 18, "keys": k, "events": [[6, "hit"]],
                   "swaps": {"smear_arm_r": [[0, "off"], [6, "on"], [8, "off"]], "hand_r": [[0, "fist"]], "hand_l": [[0, "fist"]],
                             "eyes": [[0, "open"], [2, "narrow"], [6, "wide"], [10, "open"]],
                             "brows": [[0, "angry"]], "mouth": [[0, "closed"], [2, "frown"], [6, "wide"], [12, "smile"]]}}

    # hurt: snap back, held wince, recover
    k = {}
    put(k, "hips", [K(0), K(2, 0, -26, 0), K(10, 0, -10, 0), K(14, 0)])
    put(k, "torso", [K(0), K(2, -16, 0, 0, 0.94), K(10, -6), K(14, 0)])
    put(k, "head", [K(0), K(2, -14, -6, 0), K(10, -4), K(14, 0)])
    put(k, up("l", "arm"), [K(0, 20), K(2, 60), K(10, 20)])
    put(k, up("r", "arm"), [K(0, -20), K(2, -60), K(10, -20)])
    A["hurt"] = {"fps": 12, "loop": False, "length": 16, "keys": k, "events": [[2, "fx:hit_light"]],
                 "swaps": {"eyes": [[0, "hurt"], [10, "open"]], "brows": [[0, "worried"]], "mouth": [[0, "scream"], [4, "frown"]],
                           "hand_l": [[0, "open"]], "hand_r": [[0, "open"]]}}

    # ko: stagger, topple, held flat
    k = {}
    put(k, "root", [K(0), K(4, -10, -10, 0), K(8, 40, 10, 0), K(12, 84, 30, 0)])
    put(k, "head", [K(0), K(4, -10), K(12, 6)])
    put(k, up("l", "arm"), [K(0, 30), K(8, 120), K(12, 160)])
    put(k, up("r", "arm"), [K(0, -30), K(8, -90), K(12, -150)])
    put(k, up("l", "leg"), [K(0), K(12, 10)])
    put(k, up("r", "leg"), [K(0), K(12, -14)])
    A["ko"] = {"fps": 12, "loop": False, "length": 24, "keys": k, "events": [[12, "fx:stars_ko"]],
               "swaps": {"eyes": [[0, "hurt"], [12, "blink"]], "brows": [[0, "worried"]], "mouth": [[0, "scream"], [12, "tongue"]],
                         "hand_l": [[0, "open"]], "hand_r": [[0, "open"]]}}

    # victory: crouch, jump with fists up, held cheer
    k = {}
    put(k, "hips", [K(0, 0, 0, 10), K(2, 0, 0, -50), K(10, 0, 0, 0), K(12, 0, 0, 6), K(16, 0, 0, 0)])
    put(k, "torso", [K(0, 0, 0, 0, 0.94), K(2, 0, 0, 0, 1.06), K(10, 0, 0, 0, 1.0)])
    put(k, "head", [K(0, 0, 0, 4), K(2, -6), K(10, 4), K(16, 0)])
    put(k, up("l", "arm"), [K(0, 20), K(2, 160), K(10, 150), K(16, 160)])
    put(k, up("r", "arm"), [K(0, -20), K(2, -160), K(10, -150), K(16, -160)])
    put(k, up("l", "leg"), [K(0), K(2, 14), K(10, 0)])
    put(k, up("r", "leg"), [K(0), K(2, -14), K(10, 0)])
    A["victory"] = {"fps": 12, "loop": False, "length": 24, "keys": k, "events": [[2, "fx:confetti"]],
                    "swaps": {"eyes": [[0, "happy"]], "brows": [[0, "raised"]], "mouth": [[0, "smile"], [2, "wide"], [10, "smile"]],
                              "hand_l": [[0, "fist"]], "hand_r": [[0, "fist"]]}}

    # special: long wind-up spin, scream, double smear haymaker, big held follow-through
    k = {}
    put(k, "hips", [K(0), K(4, 0, -16, 8), K(10, 0, -20, 10), K(12, 0, 30, -6), K(16, 0, 40, 0), K(22, 0)])
    put(k, "torso", [K(0), K(4, -20), K(10, -26, 0, 0, 0.92), K(12, 24, 0, 0, 1.08), K(16, 18), K(22, 0)])
    put(k, "head", [K(0), K(4, -10), K(10, -12), K(12, 10), K(22, 0)])
    put(k, r_arm, [K(0, -40), K(4, 50), K(10, 70), K(12, -95, 0, 0, 0.01), K(16, -95), K(22, -30)])
    put(k, lo("r", "arm"), [K(0, 90), K(12, 0), K(22, 60)])
    put(k, up("l", "arm"), [K(0, 40), K(4, 90), K(12, 30), K(22, 30)])
    put(k, up("l", "leg"), [K(0), K(10, 16), K(12, -10), K(22, 0)])
    put(k, up("r", "leg"), [K(0), K(10, -6), K(12, 16), K(22, 0)])
    A["special"] = {"fps": 12, "loop": False, "length": 26, "keys": k, "events": [[12, "hit"], [12, "fx:hit_crit"]],
                    "swaps": {"smear_arm_r": [[0, "off"], [12, "on"], [16, "off"]], "hand_r": [[0, "fist"]], "hand_l": [[0, "fist"]],
                              "eyes": [[0, "narrow"], [10, "wide"], [16, "happy"]], "brows": [[0, "angry"]],
                              "mouth": [[0, "closed"], [4, "frown"], [10, "scream"], [16, "smile"]]}}
    return A

