# Cooperative play

The target is 2 to 8 players. Start network validation with two clients before expanding party size.

Players share information, trade objects and help each other escape. Physical interactions under consideration include carrying an oversized item together, boosting a friend onto a shelf, pulling a wagon and operating a mechanism from several positions.

## Communication

Voice, emotes and pings should support coordination. A draft voice treatment lets teammates hear speech while adults hear babbling. Proximity effects and occasional supernatural interference need testing so they do not obscure necessary information. A microphone should not be the only way to contribute.

Deception can come from a supernatural double, possessed character or false clue. A mandatory player-traitor role is outside the current design.

## Campaign ownership

The current architecture candidate separates a host-owned campaign from personal character unlocks. The host selects the world; visitors retain their own progression. A nursery lobby could use getting into bed as a readiness signal.

Resolve major story votes, missed chapters, reward sharing and different character ages before finalizing persistence. Disconnects must preserve agreed checkpoints rather than silently losing a session.

The implemented rules for host validation, player ids, reconnects and checkpoints after host loss are in [networking](../architecture/networking.md).
