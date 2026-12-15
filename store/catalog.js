// The menu and the showcase can point to different releases. Keep mode=play
// and the human seat explicit when launching a preset in a showcase client.
const gamesHost = 'https://games.polyworld.gg/games/';
const lvdMatch = 'light-vs-dark/releases/aa659681cf9d-showcase-20261203/index.html?mode=play&player=1';
const arenaMatch = 'gota/index.html?mode=play&bot=base.bas:9&player=1';
const dungeon = 'call-to-adventure/index.html?mode=play&bot=base.bas:3&player=1';
const cards = 'cards-and-casters/play/index.html';
const cogs = 'cogs-vs-clips/index.html?mode=play';

const featured = ['light-vs-dark', 'gods-of-the-arena', 'cards-and-casters', 'fortcraft'];

const games = [
  {
    id: 'light-vs-dark', title: 'Light vs Dark', genre: 'Strategy', modes: ['Single-player', 'Multiplayer'],
    description: 'Build your base, raise an army, and outsmart rival commanders in real-time battles.',
    official: { version: 'v154', path: 'light-vs-dark/play/index.html', text: 'Choose your map and opponents, or join an online lobby.' },
    variants: [
      { name: 'Five-minute duel', icon: 'timer', text: 'Take on one bot in a race against the clock.', path: lvdMatch + '&bot=base.bas:1&seconds=300' },
      { name: 'Six kingdoms', icon: 'crown', text: 'Share the battlefield with five bot commanders.', path: lvdMatch + '&bot=base.bas:5' }
    ]
  },
  {
    id: 'gods-of-the-arena', title: 'Gods of the Arena', genre: 'Battle arena', modes: ['Single-player', 'Multiplayer'],
    description: 'Pick a hero, fight through the lanes with your team of five, and bring down the enemy fort.',
    official: { version: 'v89', path: 'gota/play/index.html', text: 'Set up a local battle or start an online match.' },
    variants: [
      { name: 'Open draft', icon: 'users', text: 'Pick any hero, even one another player already chose.', path: arenaMatch + '&draft-mode=open' },
      { name: 'Double waves', icon: 'bolt', text: 'New minions march down the lanes every ten seconds.', path: arenaMatch + '&spawn-interval=10' }
    ]
  },
  {
    id: 'call-to-adventure', title: 'Call to Adventure', genre: 'Role-playing', modes: ['Single-player'],
    description: 'Explore a dungeon with three rival adventurers. Defeat monsters, find treasure, and escape with the most gold.',
    official: { version: 'v27', path: dungeon, text: 'Start a four-hero dungeon run against three bots.' },
    variants: [
      { name: 'Dungeon dash', icon: 'timer', text: 'Collect as much gold as you can in five minutes.', path: dungeon + '&seconds=300' },
      { name: 'Vault 743', icon: 'gem', text: 'Replay the same dungeon layout and perfect your route.', path: dungeon + '&seed=743' }
    ]
  },
  {
    id: 'cards-and-casters', title: 'Cards and Casters', genre: 'Card games', modes: ['Single-player', 'Multiplayer'],
    description: 'Choose your class, summon minions, and cast spells in a card battle where the last hero standing wins.',
    official: { path: cards, text: 'Join a table for two to seven heroes.' },
    variants: [
      { name: 'Four at the table', icon: 'cards', text: 'Choose a class and play against three bots.', path: cards + '?players=4&player=1&server=' },
      { name: 'Full house', icon: 'users', text: 'Outlast six bots in a seven-way card battle.', path: cards + '?players=7&player=1&server=' }
    ]
  },
  {
    id: 'fortcraft', title: 'Fortcraft', genre: 'Sandbox', modes: ['Single-player', 'Multiplayer'],
    description: 'Explore a world made of blocks. Grow a garden, build a fort, or shape an entire landscape with friends.',
    official: { path: 'fortcraft/play/index.html', text: 'Start building on your own or with other players.' },
    variants: [
      { name: 'Classic build', icon: 'box', text: 'Visit the earlier edition from the Polyworld showcase.', path: 'fortcraft/releases/0e470603cdba/play/index.html' }
    ]
  },
  {
    id: 'galcon', title: 'Galcon', genre: 'Strategy', modes: ['Single-player', 'Multiplayer'],
    description: 'Send fleets from planet to planet. Capture new worlds to grow your forces faster than your rivals.',
    official: { path: 'galcon/play/index.html', text: 'Enter your name, then choose solo or online play.' },
    variants: [
      { name: 'Galcon Next', icon: 'world', text: 'Play the alternate client on Polyworld Next.', path: 'https://polyworld.gg/next/play/galcon/' }
    ]
  },
  {
    id: 'titan-ascension', title: 'Titan Ascension', genre: 'Strategy', modes: ['Single-player', 'Multiplayer'],
    description: 'Establish a lunar base and command a mechanized force across the craters of the Moon.',
    official: { version: 'v141', path: 'titan-ascension/play.html', text: 'Start a bot skirmish or meet another commander online.' },
    variants: [
      { name: 'Lunar blitz', icon: 'timer', text: 'Play a short skirmish with a five-minute limit.', path: 'titan-ascension/play.html?seconds=300' },
      { name: 'Classic build', icon: 'box', text: 'Return to the earlier lunar battlefield release.', path: 'titan-ascension/releases/069caf7c7785/ta.html' }
    ]
  },
  {
    id: 'cogs-vs-clips', title: 'Cogs vs Clips', genre: 'Strategy', modes: ['Single-player'],
    description: 'Follow four teams of mechanical Cogs as they compete for territory in a live factory simulation.',
    official: { version: 'v0.1.4', path: cogs, text: 'Run the simulation at its original speed.' },
    variants: [
      { name: 'Double shift', icon: 'timer', text: 'Run the factory at twice its normal speed.', path: cogs + '&speed=2' },
      { name: 'Overdrive', icon: 'bolt', text: 'Watch the contest unfold at four times the speed.', path: cogs + '&speed=4' }
    ]
  }
];
