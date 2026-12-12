# LvD build-order timings

The planner starts from an uncontested 1v1 Battle Map opening on seed 42. It
closes each goal over the dependencies in `games/light_vs_dark/content.nim`,
computes the resource bill, and schedules construction, training, research, and
casts against available workers, food, and production queues. Farms count
toward both the resource bill and the food capacity needed to train each unit.
The mixed army requires both Necrolytes and completed Flesh Bind research.
The Guard Tower and Cannon Tower benchmarks each require two completed weapon
upgrades and the buildings that unlock them.

The search varies the starting mine and wood split, the number and destination
of trained workers, which workers build, the use of a Lumber Mill as an economic
investment, the number of parallel production buildings, and spending priorities.
Workers can switch resources when their current stockpile covers every remaining
expense of that resource. The opening starts with 1,000 gold, 400 wood, and five
peons. The nominal model estimates nine-second gold and 42-second wood trips,
with 34-second wood trips near a Lumber Mill. It caps gold income to approximate
a single active worker inside each mine.

The search uses the game's production durations, food, prices, and mana. Each
Church shares a slot between research and training. The Spider benchmark ends
when eight Spiders are alive at once. The model searches schedules with two to
eight Warlocks and one to three Churches, at 60 mana per Spider and a maximum
of four Spiders per cast. Warlocks train in 36 game seconds. Summon Daemon takes
56 game seconds to research and costs 255 mana to cast. A Warlock starts with
85 mana and gains one mana every 40 ticks. A full charge takes about 283 game
seconds.

A separate expansion search covers the mixed army, Riders, Catapults, Guard
Towers, Cannon Towers, Spiders, and Daemon. The model adds one Town Hall and
three miners. The summon model also evaluates staffing the expansion with six,
nine, or twelve trained workers. The engine checks both expansion mines and
can test transferring existing miners. An expansion run needs the second Hall
and the planned mining assignments as well as the goal itself.

The planner ranks feasible schedules under its economy approximation and keeps
alternatives with different staffing and production capacity. The game runner
then measures the schedules with real placement, travel, discrete deliveries,
congestion, and cast readiness. The reported times use the fastest measured
opening in each tested group. The opponent stays idle to isolate the opening.
The measurements use the match clock. Each poster card shows the goal lineup
and finish time for the fastest measured opening, with one Hall preferred when
the times tie. Cards are sorted by finish time, fastest first. The icon
sequence reads left to right, then down. It combines
worker assignments, transfers, and unit training with construction and
research. A plus identifies training, resource badges show assignments and
switches, and a green spark identifies a spell cast. The report retains exact
order timestamps, the top model plan, and the best replay in each economy group.
The recorded Warlock positioning orders make room to summon eight live Spiders.
Workers sent toward the trees reveal a valid harvest target before they start
chopping.
The current summon benchmarks use a 1,500-gold Warlock, 6,000-gold Spider
research, and 8,000-gold Daemon research. The starting mine holds enough gold
to fund both home economy openings. The two-Hall alternatives measure whether
the extra mines offset the cost and time of expanding.

```sh
nim c -d:release --out:/tmp/lvd-build-order-plan tools/lvd/build_order_plan.nim
/tmp/lvd-build-order-plan /tmp/lvd-build-order-battle.json 24
nim c -d:headless --out:/tmp/lvd-build-order-sim tools/lvd/build_order_sim.nim
python3 tools/lvd/check_build_orders.py /tmp/lvd-build-order-sim /tmp/lvd-build-order-battle.json \
  docs/lvd-balance/build-orders.json --seeds 28 --alternatives 40 --rounds 2
nim c -r --out:/tmp/lvd-build-army-render tools/lvd/render_armies.nim \
  docs/lvd-balance/build-armies --build-goals docs/lvd-balance/build-orders.json
nim c -r --out:/tmp/lvd-build-order-poster tools/lvd/build_order_poster.nim docs/lvd-balance/build-orders.json
nim c -r -d:release --out:/tmp/test-lvd-build-order-plan tests/test_lvd_build_order_plan.nim
nim c -r -d:headless --out:/tmp/test-lvd-build-order-sim tests/test_lvd_build_order_sim.nim
python3 -m unittest discover -s tests -p 'test_lvd_build_order_report.py'
```

The measured search first replays modeled candidates in each economy group.
Two refinement rounds test changes to the mine and wood split, reserve spending,
production priority, and spell timing. These results apply to the tested
openings on this map seed.

The replay search distributes candidates across the available CPU cores, even
when benchmarking one goal. Each worker runs an isolated game process. Pass
`--jobs N` to cap concurrency or `--jobs 1` for a serial run. Candidate order
and tie-breaking are shared across serial and parallel runs.

The plan command accepts a candidate count, an optional `all` or goal ID filter,
a JSON economy profile (or `-` for defaults), and an optional `both`, `one-base`,
or `expansion` mode. The optional `build_order_economy_battle.json` profile
uses separate mining and woodcutting measurements to generate new candidates.
