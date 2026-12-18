# Recovering movement from unusable ability aim

An unavailable ability could leave the human client in targeting mode. The
activation helper checked cooldown but allowed an aimed spell with insufficient
mana or no charges. Subsequent right-clicks kept trying that selected spell,
and the rejection path returned before submitting an ordinary movement order.
This can look like the hero has stopped obeying commands.

The client now checks resource readiness using the learned rank's mana cost.
It refuses unavailable activation and retires existing aim if the spell loses
its mana, charge or readiness. Both cursor updates and order dispatch refresh
this state. An invalid right-click aim returns to ordinary contextual orders;
an invalid left-click can retain aim for another target. Valid right-click
casts and out-of-range walk-to-cast commands retain their existing behavior.
Unlearned hotkeys still request the existing locked-ability error path.

This is a verified input defect, not a reconstruction of the reported match.
The game log contained no crash, and the exact hero/effect in that match was
not established. Temporary stuns, roots and taunts can still legitimately block
commands. Escape cancels aiming; Stop also cancels queued orders/casts.

Regression checks execute the production human input procedures, including
mana lost while aiming, invalid-target right-click recovery, retained invalid
left-click aiming, valid right-click confirmation, rank-dependent mana costs,
all heroes' resource gates and empty charges. Existing spell and control
suites cover casting costs, effect expiration and movement after stun/root.
The graphical client builds. No simulation rules or replay version changed.
