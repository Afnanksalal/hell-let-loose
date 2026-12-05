# Rhythm battle

Prototype implementation of D010. A battle alternates turns between the party (in join order) and the enemy. Every turn is played: the party picks a move and plays its note chart to attack, and the player defends each enemy move by playing the enemy's chart.

## Turn flow

1. Upkeep: the actor's status effects tick (damage or healing), then each status loses one turn.
2. Party turn: choose a move card, then play its chart. Accuracy sets the move's strength.
3. Enemy turn: the enemy picks a move (never the same one twice in a row). The player plays its chart. Defense accuracy cuts the damage and the odds of its status landing.
4. The resolver applies the result and returns events (damage, heal, status applied, crit, weakness, downed). The scene plays them one by one.
5. The battle ends when the enemy or every baby is at 0 HP.

## Rhythm step

Four lanes: left, down, up, right (`lane_left`, `lane_down`, `lane_up`, `lane_right`; arrow keys or D F J K). Each chart starts after a four-beat count-in.

| Grade | Window around the note |
| --- | --- |
| Perfect | 45 ms or less |
| Good | 90 ms or less |
| Ok | 140 ms or less |
| Miss | later or never |

Accuracy is the mean grade value over all notes: perfect 1.0, good 0.75, ok 0.4, miss 0. A press that hits no note costs nothing.

A **crit** needs a full combo (no misses) with at least 75 percent perfects. Crits add 50 percent damage, show a hit-stop and a large screen shake.

## Numbers

- Party damage: `power * lerp(0.4, 1.5, accuracy)`, times status multipliers.
- Defended enemy damage: `power * lerp(1.3, 0.2, defense accuracy)`.
- Weakness: 1.5 times damage when the move id equals the enemy's `weakness`.
- Heal: `power * lerp(0.4, 1.5, accuracy)`, capped at max HP.
- A buff or debuff needs accuracy of at least 0.25 to land. Against a defended enemy status, each point of defense accuracy cuts the chance by 75 percent.

## Clock

If `res://assets/audio/music/battle_01.ogg` or `.wav` exists, it plays from the start of each chart. Otherwise a 120 BPM metronome ticks with a generated click. Charts count in beats from 0. Notes are judged by the client against its own clock (D015).

## Statuses

| Status | Effect for 3 turns |
| --- | --- |
| Sticky | 4 damage per turn, deals 20 percent less damage |
| Sleepy | Deals 40 percent less damage |
| Hyped | Deals 40 percent more damage, takes 15 percent more, 2 damage per turn |
| Spooked | Takes 40 percent more damage, 3 damage per turn |
| Cozy | Takes half damage, heals 3 per turn |

## Moves and enemies

Baby moves: Tantrum Wail (debuff), Diaper Bomb, Binky Blast, Nap Shield (buff), Teething Chomp, Rattle Rush (buff), Spit-Up Splash, Cuddle Heal (heal). Enemies: the Sock Monster (weak to Spit-Up Splash) and the Haunted Mobile (weak to Rattle Rush), each with three moves. All of these are draft content (see D010) and live as Resources in `game/data/moves/`.

A move whose `mem_<move_id>` quality is below 0.2 is greyed out as FORGOTTEN and cannot be chosen. A baby with no usable move loses the turn.

## Entry API

```gdscript
var battle: HllBattle = load("res://game/scenes/battle/battle.tscn").instantiate()
add_child(battle)
battle.finished.connect(func(won: bool) -> void: print(won))
battle.start(campaign_state, party, &"sock_monster")
```

`party` is an array of `{id, name, max_hp, moves, onesie, skin}`. On finish the battle sets `night_won` and `night_lost` on the `CampaignState` and logs a `battle` journal event.

## Demo

Run `game/scenes/battle/battle.tscn` on its own: two babies against the Sock Monster, one local player. Left/Right and Space choose a move, lane keys play the notes, Space restarts after the fight.

## Known limits

Single-player input only; networked score reports and 8-player turn order are not implemented (open in D010 and D015). Characters are drawn with code shapes until final art exists.
