# LvD build-order timings

The planner starts from an uncontested 1v1 Battle Map opening on seed 42. It
closes each goal over the dependencies in `games/light_vs_dark/content.nim`,
computes the resource bill, and schedules construction, training, research, and
casts against available workers, food, and production queues. The mixed army
requires both Necrolytes and completed Flesh Bind research. The base Towers
milestone ends when both unarmed scouting structures finish. The optional Guard
Tower milestone includes the weapon upgrades.

The search varies the starting mine and wood split, the number and destination
of trained workers, which workers build, the use of a Lumber Mill as an economic
investment, the number of parallel production buildings, and spending priorities.
Workers can switch resources when their current stockpile covers every remaining
expense of that resource. The opening starts with 1,000 gold, 400 wood, and five
peons. The nominal model estimates nine-second gold and 42-second wood trips,
with 34-second wood trips near a Lumber Mill. It caps gold income to approximate
a single active worker inside each mine.

The search uses the game's production durations, food, prices, and mana. Each
Church shares a slot between research and training. Four Spiders can come from
one Warlock or split across several, at 60 mana each. A Daemon costs 255 mana and
a Warlock starts at 85, so a full charge takes about 142 game seconds.

A separate expansion search covers the mixed army, Riders, Catapults, Spiders,
Daemon, and optional Guard Towers. It adds one Town Hall and three peons, with two
routed to one nearby expansion mine and one to the other. That comparison requires
the Hall and the three mining assignments as well as the goal itself.

The planner ranks feasible schedules under its economy approximation and keeps
alternatives with different staffing and production capacity. The game runner
then measures the schedules with real placement, travel, discrete deliveries,
congestion, and cast readiness. The reported times use the fastest measured
opening in each tested group. The opponent stays idle to isolate the opening.
The measurements use the match clock, and the poster shows when orders are
issued. The report retains the model's top plan, its first game replay, the
fastest observed order and the best replay in each economy group.

```sh
nim c -d:release --out:/tmp/lvd-build-order-plan tools/lvd/build_order_plan.nim
/tmp/lvd-build-order-plan /tmp/lvd-build-order-battle.json 24
nim c -d:headless --out:/tmp/lvd-build-order-sim tools/lvd/build_order_sim.nim
python3 tools/lvd/check_build_orders.py /tmp/lvd-build-order-sim /tmp/lvd-build-order-battle.json \
  docs/lvd-balance/build-orders.json --seeds 28 --alternatives 40 --rounds 2 --jobs 5
nim c -r --out:/tmp/lvd-build-order-poster tools/lvd/build_order_poster.nim docs/lvd-balance/build-orders.json
nim c -r -d:release --out:/tmp/test-lvd-build-order-plan tests/test_lvd_build_order_plan.nim
nim c -r -d:headless --out:/tmp/test-lvd-build-order-sim tests/test_lvd_build_order_sim.nim
python3 -m unittest discover -s tests -p 'test_lvd_build_order_report.py'
```

The measured search first replays modeled candidates in each economy group.
Two refinement rounds test changes to the mine and wood split, reserve spending,
production priority, and spell timing. These results apply to the tested
openings on this map seed.

The plan command accepts a candidate count, an optional `all` or goal ID filter,
a JSON economy profile (or `-` for defaults), and an optional `both`, `one-base`,
or `expansion` mode. The optional `build_order_economy_battle.json` profile
uses separate mining and woodcutting measurements to generate new candidates.
