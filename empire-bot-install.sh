#!/bin/bash
set -e

echo "======================================"
echo "        EmpireBot Installer"
echo "======================================"

read -p "Discord Bot Token: " DISCORD_TOKEN
read -p "Discord Client ID: " CLIENT_ID
read -p "Allowed Channel IDs (comma separated, no spaces): " ALLOWED_CHANNEL_IDS

echo && echo ">> Updating system..."
apt update && apt upgrade -y
apt install -y curl git build-essential sqlite3

echo && echo ">> Installing Node.js 20..."
curl -fsSL https://deb.nodesource.com/setup_20.x | bash -
apt install -y nodejs

echo && echo ">> Installing PM2..."
npm install -g pm2

echo && echo ">> Scaffolding project..."
mkdir -p ~/discord-bot/src/commands/utility
mkdir -p ~/discord-bot/src/commands/fun
mkdir -p ~/discord-bot/src/events
mkdir -p ~/discord-bot/src/database
mkdir -p ~/discord-bot/data
cd ~/discord-bot

# ---------- package.json ----------
cat > package.json << 'EOF'
{
  "name": "discord-bot",
  "version": "1.0.0",
  "main": "dist/index.js",
  "scripts": {
    "build": "tsc",
    "start": "node dist/index.js",
    "dev": "ts-node src/index.ts"
  },
  "dependencies": {
    "discord.js": "^14.0.0",
    "dotenv": "^16.0.0",
    "node-fetch": "^2.0.0",
    "he": "^1.2.0",
    "better-sqlite3": "^9.0.0"
  },
  "devDependencies": {
    "typescript": "^5.0.0",
    "ts-node": "^10.0.0",
    "@types/node": "^20.0.0",
    "@types/node-fetch": "^2.0.0",
    "@types/he": "^1.2.0",
    "@types/better-sqlite3": "^7.0.0"
  }
}
EOF

# ---------- tsconfig.json ----------
cat > tsconfig.json << 'EOF'
{
  "compilerOptions": {
    "target": "ES2020",
    "module": "commonjs",
    "lib": ["ES2020"],
    "outDir": "./dist",
    "rootDir": "./src",
    "strict": true,
    "esModuleInterop": true,
    "skipLibCheck": true,
    "forceConsistentCasingInFileNames": true,
    "resolveJsonModule": true
  },
  "include": ["src/**/*"],
  "exclude": ["node_modules", "dist"]
}
EOF

# ---------- .gitignore ----------
cat > .gitignore << 'EOF'
node_modules/
dist/
.env
data/
EOF

# ---------- .env ----------
cat > .env << EOF
DISCORD_TOKEN=${DISCORD_TOKEN}
CLIENT_ID=${CLIENT_ID}
ALLOWED_CHANNEL_IDS=${ALLOWED_CHANNEL_IDS}
EOF

echo && echo ">> Installing dependencies..."
npm install

# ---------- src/database/db.ts ----------
cat > src/database/db.ts << 'EOF'
import Database from 'better-sqlite3';
import path from 'path';
const db = new Database(path.join(__dirname, '../../data/bot.db'));
db.pragma('journal_mode = WAL');
db.exec(`
  CREATE TABLE IF NOT EXISTS users (
    user_id TEXT PRIMARY KEY, username TEXT NOT NULL, points INTEGER DEFAULT 0,
    hangman_wins INTEGER DEFAULT 0, hangman_losses INTEGER DEFAULT 0,
    trivia_correct INTEGER DEFAULT 0, trivia_incorrect INTEGER DEFAULT 0,
    blackjack_wins INTEGER DEFAULT 0, blackjack_losses INTEGER DEFAULT 0, blackjack_ties INTEGER DEFAULT 0,
    slotmachine_spins INTEGER DEFAULT 0, slotmachine_jackpots INTEGER DEFAULT 0, slotmachine_points INTEGER DEFAULT 0,
    rps_wins INTEGER DEFAULT 0, rps_losses INTEGER DEFAULT 0, rps_ties INTEGER DEFAULT 0,
    hol_best_streak INTEGER DEFAULT 0, hol_total_games INTEGER DEFAULT 0,
    coinflip_heads INTEGER DEFAULT 0, coinflip_tails INTEGER DEFAULT 0,
    created_at TEXT DEFAULT (datetime('now')), updated_at TEXT DEFAULT (datetime('now'))
  )
`);
export function ensureUser(userId: string, username: string): void {
  db.prepare(`INSERT INTO users (user_id, username) VALUES (?, ?) ON CONFLICT(user_id) DO UPDATE SET username = excluded.username, updated_at = datetime('now')`).run(userId, username);
}
export function getUser(userId: string): any { return db.prepare('SELECT * FROM users WHERE user_id = ?').get(userId); }
export function addPoints(userId: string, points: number): void { db.prepare(`UPDATE users SET points = points + ?, updated_at = datetime('now') WHERE user_id = ?`).run(points, userId); }
export function incrementStat(userId: string, stat: string, amount: number = 1): void { db.prepare(`UPDATE users SET ${stat} = ${stat} + ?, updated_at = datetime('now') WHERE user_id = ?`).run(amount, userId); }
export function updateIfHigher(userId: string, stat: string, value: number): void { db.prepare(`UPDATE users SET ${stat} = MAX(${stat}, ?), updated_at = datetime('now') WHERE user_id = ?`).run(value, userId); }
export function getLeaderboard(limit: number = 10): any[] { return db.prepare(`SELECT * FROM users ORDER BY points DESC LIMIT ?`).all(limit); }
export default db;
EOF

# ---------- src/index.ts ----------
cat > src/index.ts << 'EOF'
import { Client, Collection, GatewayIntentBits } from 'discord.js';
import * as dotenv from 'dotenv';
import * as fs from 'fs';
import * as path from 'path';
dotenv.config();
interface BotClient extends Client { commands: Collection<string, any>; }
const client = new Client({ intents: [GatewayIntentBits.Guilds, GatewayIntentBits.GuildMessages, GatewayIntentBits.MessageContent, GatewayIntentBits.GuildMembers] }) as BotClient;
client.commands = new Collection();
for (const folder of fs.readdirSync(path.join(__dirname, 'commands'))) {
  for (const file of fs.readdirSync(path.join(__dirname, 'commands', folder)).filter(f => f.endsWith('.ts') || f.endsWith('.js'))) {
    const cmd = require(path.join(__dirname, 'commands', folder, file));
    if ('data' in cmd && 'execute' in cmd) client.commands.set(cmd.data.name, cmd);
  }
}
for (const file of fs.readdirSync(path.join(__dirname, 'events')).filter(f => f.endsWith('.ts') || f.endsWith('.js'))) {
  const event = require(path.join(__dirname, 'events', file));
  if (event.once) client.once(event.name, (...args: any[]) => event.execute(...args));
  else client.on(event.name, (...args: any[]) => event.execute(...args));
}
client.login(process.env.DISCORD_TOKEN);
EOF

# ---------- src/events/ready.ts ----------
cat > src/events/ready.ts << 'EOF'
import { Client, Events } from 'discord.js';
module.exports = { name: Events.ClientReady, once: true, execute(client: Client) { console.log(`✅ Logged in as ${client.user?.tag}`); } };
EOF

# ---------- src/events/interactionCreate.ts ----------
cat > src/events/interactionCreate.ts << 'EOF'
import { Events, Interaction } from 'discord.js';
const ALLOWED = (process.env.ALLOWED_CHANNEL_IDS ?? '').split(',').map(id => id.trim()).filter(id => id.length > 0);
module.exports = {
  name: Events.InteractionCreate,
  async execute(interaction: Interaction) {
    if (!interaction.isChatInputCommand()) return;
    if (ALLOWED.length > 0 && !ALLOWED.includes(interaction.channelId)) {
      await interaction.reply({ content: `❌ Commands only allowed in: ${ALLOWED.map(id => `<#${id}>`).join(', ')}`, flags: 64 }); return;
    }
    const command = (interaction.client as any).commands.get(interaction.commandName);
    if (!command) { console.error(`No command: ${interaction.commandName}`); return; }
    try { await command.execute(interaction); } catch (error) {
      console.error(error);
      const msg = { content: 'There was an error executing this command!', flags: 64 };
      if (interaction.replied || interaction.deferred) await interaction.followUp(msg); else await interaction.reply(msg);
    }
  },
};
EOF

# ---------- src/deploy-commands.ts ----------
cat > src/deploy-commands.ts << 'EOF'
import { REST, Routes } from 'discord.js';
import * as dotenv from 'dotenv';
import * as fs from 'fs';
import * as path from 'path';
dotenv.config();
const commands: any[] = [];
for (const folder of fs.readdirSync(path.join(__dirname, 'commands'))) {
  for (const file of fs.readdirSync(path.join(__dirname, 'commands', folder)).filter(f => f.endsWith('.ts') || f.endsWith('.js'))) {
    const cmd = require(path.join(__dirname, 'commands', folder, file));
    if ('data' in cmd) commands.push(cmd.data.toJSON());
  }
}
const rest = new REST().setToken(process.env.DISCORD_TOKEN!);
(async () => {
  console.log(`Registering ${commands.length} global slash commands...`);
  await rest.put(Routes.applicationCommands(process.env.CLIENT_ID!), { body: commands });
  console.log('✅ Commands registered!');
})();
EOF

# ---------- src/commands/utility/ping.ts ----------
cat > src/commands/utility/ping.ts << 'EOF'
import { ChatInputCommandInteraction, SlashCommandBuilder } from 'discord.js';
module.exports = {
  data: new SlashCommandBuilder().setName('ping').setDescription('Check bot latency'),
  async execute(interaction: ChatInputCommandInteraction) {
    const sent = await interaction.reply({ content: 'Pinging...', fetchReply: true });
    await interaction.editReply(`🏓 Pong! Latency: **${sent.createdTimestamp - interaction.createdTimestamp}ms** | API: **${interaction.client.ws.ping}ms**`);
  },
};
EOF

# ---------- src/commands/utility/help.ts ----------
cat > src/commands/utility/help.ts << 'EOF'
import { ChatInputCommandInteraction, SlashCommandBuilder, EmbedBuilder } from 'discord.js';
const COMMANDS = [
  { category: '🎮 Games',   name: '/hangman',          description: 'Play Hangman with live dictionary words'         },
  { category: '🎮 Games',   name: '/trivia',            description: 'Answer a trivia question with optional category' },
  { category: '🎮 Games',   name: '/blackjack',         description: 'Play Blackjack against the dealer'              },
  { category: '🎮 Games',   name: '/slotmachine',       description: 'Spin the slot machine'                          },
  { category: '🎮 Games',   name: '/rockpaperscissors', description: 'Play Rock Paper Scissors against the bot'       },
  { category: '🎮 Games',   name: '/higherorlower',     description: 'Guess if the next number is higher or lower'    },
  { category: '🎮 Games',   name: '/coinflip',          description: 'Flip a coin'                                    },
  { category: '🎮 Games',   name: '/roll',              description: 'Roll a dice with a custom number of sides'      },
  { category: '🎮 Games',   name: '/meme',              description: 'Fetch a random meme'                            },
  { category: '🛠️ Utility', name: '/weather',           description: 'Get the current weather for any city or ZIP'    },
  { category: '🛠️ Utility', name: '/balance',           description: 'Check your points and game stats'               },
  { category: '🛠️ Utility', name: '/leaderboard',       description: 'See the top 10 players by points'              },
  { category: '🛠️ Utility', name: '/ping',              description: 'Check the bot latency'                          },
  { category: '🛠️ Utility', name: '/help',              description: 'Show this help menu'                            },
];
module.exports = {
  data: new SlashCommandBuilder().setName('help').setDescription('Show all available commands'),
  async execute(interaction: ChatInputCommandInteraction) {
    const cats = [...new Set(COMMANDS.map(c => c.category))];
    const embed = new EmbedBuilder().setTitle('📋 Help — All Commands').setColor(0x5865f2).setDescription('Here are all available commands:');
    for (const cat of cats) embed.addFields({ name: cat, value: COMMANDS.filter(c => c.category === cat).map(c => `**${c.name}** — ${c.description}`).join('\n') });
    await interaction.reply({ embeds: [embed], flags: 64 });
  },
};
EOF

# ---------- src/commands/utility/weather.ts ----------
cat > src/commands/utility/weather.ts << 'EOF'
import { ChatInputCommandInteraction, SlashCommandBuilder, EmbedBuilder } from 'discord.js';
import fetch from 'node-fetch';
async function getCoords(q: string) {
  try {
    const r = await fetch(`https://geocoding-api.open-meteo.com/v1/search?name=${encodeURIComponent(q)}&count=1`);
    if (!r.ok) return null;
    const d = await r.json() as any;
    if (!d.results?.length) return null;
    const { latitude: lat, longitude: lon, name, country } = d.results[0];
    return { lat, lon, name, country };
  } catch { return null; }
}
async function getWeather(lat: number, lon: number) {
  try {
    const r = await fetch(`https://api.open-meteo.com/v1/forecast?latitude=${lat}&longitude=${lon}&current=temperature_2m,relative_humidity_2m,wind_speed_10m,weather_code&wind_speed_unit=mph&temperature_unit=celsius`);
    if (!r.ok) return null;
    return r.json();
  } catch { return null; }
}
function wDesc(code: number) {
  if (code === 0)  return { d: 'Clear sky',           e: '☀️'  };
  if (code <= 2)   return { d: 'Partly cloudy',       e: '⛅'  };
  if (code === 3)  return { d: 'Overcast',            e: '☁️'  };
  if (code <= 49)  return { d: 'Foggy',               e: '🌫️' };
  if (code <= 59)  return { d: 'Drizzle',             e: '🌦️' };
  if (code <= 69)  return { d: 'Rain',                e: '🌧️' };
  if (code <= 79)  return { d: 'Snow',                e: '❄️'  };
  if (code <= 82)  return { d: 'Rain showers',        e: '🌧️' };
  if (code <= 86)  return { d: 'Snow showers',        e: '🌨️' };
  if (code === 95) return { d: 'Thunderstorm',        e: '⛈️'  };
  if (code <= 99)  return { d: 'Storm + hail',        e: '⛈️'  };
  return { d: 'Unknown', e: '🌡️' };
}
module.exports = {
  data: new SlashCommandBuilder().setName('weather').setDescription('Get current weather for any city or ZIP!')
    .addStringOption(o => o.setName('location').setDescription('City name (e.g. London) or US ZIP (e.g. 75080)').setRequired(true)),
  async execute(interaction: ChatInputCommandInteraction) {
    await interaction.deferReply();
    const loc = interaction.options.getString('location', true);
    const coords = await getCoords(loc);
    if (!coords) { await interaction.editReply(`❌ Could not find **${loc}**.`); return; }
    const weather = await getWeather(coords.lat, coords.lon) as any;
    if (!weather) { await interaction.editReply('❌ Could not fetch weather.'); return; }
    const cur = weather.current;
    const { d, e } = wDesc(cur.weather_code);
    const tempC = cur.temperature_2m;
    const tempF = ((tempC * 9 / 5) + 32).toFixed(1);
    await interaction.editReply({ embeds: [new EmbedBuilder()
      .setTitle(`${e} Weather in ${coords.name}, ${coords.country}`).setColor(0x5865f2)
      .addFields(
        { name: 'Condition',   value: d,                                  inline: true },
        { name: 'Temperature', value: `${tempC}°C / ${tempF}°F`,          inline: true },
        { name: 'Humidity',    value: `${cur.relative_humidity_2m}%`,     inline: true },
        { name: 'Wind Speed',  value: `${cur.wind_speed_10m} mph`,        inline: true }
      ).setFooter({ text: 'Powered by Open-Meteo' })] });
  },
};
EOF

# ---------- src/commands/utility/balance.ts ----------
cat > src/commands/utility/balance.ts << 'EOF'
import { ChatInputCommandInteraction, SlashCommandBuilder, EmbedBuilder } from 'discord.js';
import { ensureUser, getUser } from '../../database/db';
module.exports = {
  data: new SlashCommandBuilder().setName('balance').setDescription('Check your points and stats!')
    .addUserOption(o => o.setName('user').setDescription("Check another user's stats").setRequired(false)),
  async execute(interaction: ChatInputCommandInteraction) {
    const target = interaction.options.getUser('user') ?? interaction.user;
    ensureUser(target.id, target.username);
    const data = getUser(target.id);
    await interaction.reply({ embeds: [new EmbedBuilder().setTitle(`📊 Stats for ${target.username}`).setColor(0x5865f2).setThumbnail(target.displayAvatarURL())
      .addFields(
        { name: '💰 Total Points', value: `${data.points}`,                                                                                                  inline: false },
        { name: '🎮 Hangman',      value: `Wins: ${data.hangman_wins} | Losses: ${data.hangman_losses}`,                                                     inline: true  },
        { name: '🧠 Trivia',       value: `Correct: ${data.trivia_correct} | Wrong: ${data.trivia_incorrect}`,                                              inline: true  },
        { name: '🃏 Blackjack',    value: `Wins: ${data.blackjack_wins} | Losses: ${data.blackjack_losses} | Ties: ${data.blackjack_ties}`,                 inline: true  },
        { name: '🎰 Slots',        value: `Spins: ${data.slotmachine_spins} | Jackpots: ${data.slotmachine_jackpots} | Pts: ${data.slotmachine_points}`,    inline: true  },
        { name: '🪨 RPS',          value: `Wins: ${data.rps_wins} | Losses: ${data.rps_losses} | Ties: ${data.rps_ties}`,                                  inline: true  },
        { name: '🎯 Higher/Lower', value: `Games: ${data.hol_total_games} | Best Streak: ${data.hol_best_streak}`,                                         inline: true  },
        { name: '🪙 Coinflip',     value: `Heads: ${data.coinflip_heads} | Tails: ${data.coinflip_tails}`,                                                 inline: true  }
      )] });
  },
};
EOF

# ---------- src/commands/utility/leaderboard.ts ----------
cat > src/commands/utility/leaderboard.ts << 'EOF'
import { ChatInputCommandInteraction, SlashCommandBuilder, EmbedBuilder } from 'discord.js';
import { getLeaderboard } from '../../database/db';
const MEDALS = ['🥇', '🥈', '🥉'];
module.exports = {
  data: new SlashCommandBuilder().setName('leaderboard').setDescription('See the top 10 players by points!'),
  async execute(interaction: ChatInputCommandInteraction) {
    const top = getLeaderboard(10);
    if (!top.length) { await interaction.reply('No players on the leaderboard yet!'); return; }
    await interaction.reply({ embeds: [new EmbedBuilder().setTitle('🏆 Leaderboard — Top Players').setColor(0xffd700)
      .setDescription(top.map((u, i) => `${MEDALS[i] ?? `**#${i + 1}**`} **${u.username}** — ${u.points} points`).join('\n'))] });
  },
};
EOF

# ---------- src/commands/fun/coinflip.ts ----------
cat > src/commands/fun/coinflip.ts << 'EOF'
import { ChatInputCommandInteraction, SlashCommandBuilder, EmbedBuilder } from 'discord.js';
import { ensureUser, incrementStat } from '../../database/db';
module.exports = {
  data: new SlashCommandBuilder().setName('coinflip').setDescription('Flip a coin!'),
  async execute(interaction: ChatInputCommandInteraction) {
    ensureUser(interaction.user.id, interaction.user.username);
    const result = Math.random() < 0.5 ? 'Heads' : 'Tails';
    incrementStat(interaction.user.id, result === 'Heads' ? 'coinflip_heads' : 'coinflip_tails');
    await interaction.reply({ embeds: [new EmbedBuilder().setTitle('🪙 Coin Flip').setDescription(`${result === 'Heads' ? '🪙' : '🟤'} **${result}!**`).setColor(0xfee75c)] });
  },
};
EOF

# ---------- src/commands/fun/roll.ts ----------
cat > src/commands/fun/roll.ts << 'EOF'
import { ChatInputCommandInteraction, SlashCommandBuilder, EmbedBuilder } from 'discord.js';
module.exports = {
  data: new SlashCommandBuilder().setName('roll').setDescription('Roll a dice!')
    .addIntegerOption(o => o.setName('sides').setDescription('Number of sides (default: 6)').setRequired(false).setMinValue(2).setMaxValue(1000)),
  async execute(interaction: ChatInputCommandInteraction) {
    const sides = interaction.options.getInteger('sides') ?? 6;
    await interaction.reply({ embeds: [new EmbedBuilder().setTitle('🎲 Dice Roll').setDescription(`You rolled **${Math.floor(Math.random() * sides) + 1}** on a **d${sides}**!`).setColor(0x5865f2)] });
  },
};
EOF

# ---------- src/commands/fun/meme.ts ----------
cat > src/commands/fun/meme.ts << 'EOF'
import { ChatInputCommandInteraction, SlashCommandBuilder, EmbedBuilder } from 'discord.js';
import fetch from 'node-fetch';
async function fetchSafeMeme(): Promise<any | null> {
  for (let i = 0; i < 5; i++) {
    try { const r = await fetch('https://meme-api.com/gimme'); if (!r.ok) return null; const d = await r.json() as any; if (!d.nsfw) return d; } catch { return null; }
  }
  return null;
}
module.exports = {
  data: new SlashCommandBuilder().setName('meme').setDescription('Fetch a random meme!'),
  async execute(interaction: ChatInputCommandInteraction) {
    await interaction.deferReply();
    const data = await fetchSafeMeme();
    if (!data) { await interaction.editReply('❌ Could not fetch a meme. Try again!'); return; }
    await interaction.editReply({ embeds: [new EmbedBuilder().setTitle(data.title).setImage(data.url).setColor(0xff4500).setFooter({ text: `👍 ${data.ups} • r/${data.subreddit}` }).setURL(data.postLink)] });
  },
};
EOF

# ---------- src/commands/fun/slotmachine.ts ----------
cat > src/commands/fun/slotmachine.ts << 'EOF'
import { ChatInputCommandInteraction, SlashCommandBuilder, EmbedBuilder } from 'discord.js';
import { ensureUser, incrementStat, addPoints } from '../../database/db';
const SYM = ['🍒', '🍋', '🍊', '🍇', '⭐', '💎'];
const PAY: Record<string, number> = { '💎💎💎': 100, '⭐⭐⭐': 50, '🍇🍇🍇': 20, '🍊🍊🍊': 15, '🍋🍋🍋': 10, '🍒🍒🍒': 5 };
module.exports = {
  data: new SlashCommandBuilder().setName('slotmachine').setDescription('Spin the slot machine!'),
  async execute(interaction: ChatInputCommandInteraction) {
    ensureUser(interaction.user.id, interaction.user.username);
    const reels = [0, 1, 2].map(() => SYM[Math.floor(Math.random() * SYM.length)]);
    const key = reels.join('');
    const payout = PAY[key] ?? 0;
    const allMatch = reels[0] === reels[1] && reels[1] === reels[2];
    const twoMatch = reels[0] === reels[1] || reels[1] === reels[2] || reels[0] === reels[2];
    incrementStat(interaction.user.id, 'slotmachine_spins');
    let title: string, color: number, result: string;
    if (allMatch && payout > 0) {
      title = '🎰 JACKPOT!'; color = 0xffd700; result = `💰 You won **${payout} points**!`;
      incrementStat(interaction.user.id, 'slotmachine_jackpots');
      incrementStat(interaction.user.id, 'slotmachine_points', payout);
      addPoints(interaction.user.id, payout);
    } else if (twoMatch) {
      title = '🎰 So close!'; color = 0xfee75c; result = '😅 Two of a kind — no payout!';
    } else {
      title = '🎰 Slot Machine'; color = 0xed4245; result = '😢 No match — better luck next time!';
    }
    await interaction.reply({ embeds: [new EmbedBuilder().setTitle(title).setColor(color)
      .addFields({ name: 'Reels', value: reels.join(' | ') }, { name: 'Result', value: result })
      .setFooter({ text: '💎💎💎=100 ⭐⭐⭐=50 🍇🍇🍇=20 🍊🍊🍊=15 🍋🍋🍋=10 🍒🍒🍒=5' })] });
  },
};
EOF

# ---------- src/commands/fun/rockpaperscissors.ts ----------
cat > src/commands/fun/rockpaperscissors.ts << 'EOF'
import { ChatInputCommandInteraction, SlashCommandBuilder, ActionRowBuilder, ButtonBuilder, ButtonStyle, ComponentType, EmbedBuilder } from 'discord.js';
import { ensureUser, incrementStat, addPoints } from '../../database/db';
type Choice = 'rock' | 'paper' | 'scissors';
const CHOICES: Choice[] = ['rock', 'paper', 'scissors'];
const EMOJIS: Record<Choice, string> = { rock: '🪨', paper: '📄', scissors: '✂️' };
const WIN_PTS = 10, TIE_PTS = 3;
function getResult(p: Choice, b: Choice): 'win' | 'lose' | 'tie' {
  if (p === b) return 'tie';
  if ((p === 'rock' && b === 'scissors') || (p === 'paper' && b === 'rock') || (p === 'scissors' && b === 'paper')) return 'win';
  return 'lose';
}
module.exports = {
  data: new SlashCommandBuilder().setName('rockpaperscissors').setDescription('Play Rock Paper Scissors against the bot!'),
  async execute(interaction: ChatInputCommandInteraction) {
    ensureUser(interaction.user.id, interaction.user.username);
    const row = new ActionRowBuilder<ButtonBuilder>().addComponents(
      CHOICES.map(c => new ButtonBuilder().setCustomId(`rps_${c}`).setLabel(`${EMOJIS[c]} ${c.charAt(0).toUpperCase() + c.slice(1)}`).setStyle(ButtonStyle.Primary))
    );
    const response = await interaction.reply({ embeds: [new EmbedBuilder().setTitle('🪨 Rock Paper Scissors').setDescription('Choose your move!').setColor(0x5865f2)], components: [row], fetchReply: true });
    const collector = response.createMessageComponentCollector({ componentType: ComponentType.Button, time: 30000, max: 1 });
    collector.on('collect', async btn => {
      if (btn.user.id !== interaction.user.id) { await btn.reply({ flags: 64, content: '❌ This is not your game!' }); return; }
      const pc = btn.customId.replace('rps_', '') as Choice;
      const bc = CHOICES[Math.floor(Math.random() * CHOICES.length)];
      const result = getResult(pc, bc);
      if (result === 'win')       { incrementStat(interaction.user.id, 'rps_wins');   addPoints(interaction.user.id, WIN_PTS); }
      else if (result === 'lose') { incrementStat(interaction.user.id, 'rps_losses'); }
      else                        { incrementStat(interaction.user.id, 'rps_ties');   addPoints(interaction.user.id, TIE_PTS); }
      const title = result === 'win' ? `🎉 You win! (+${WIN_PTS} pts)` : result === 'lose' ? '💀 You lose!' : `🤝 Tie! (+${TIE_PTS} pts)`;
      const color = result === 'win' ? 0x57f287 : result === 'lose' ? 0xed4245 : 0xfee75c;
      await btn.update({
        embeds: [new EmbedBuilder().setTitle(title).setColor(color).addFields(
          { name: 'Your Move',  value: `${EMOJIS[pc]} ${pc.charAt(0).toUpperCase() + pc.slice(1)}`, inline: true },
          { name: "Bot's Move", value: `${EMOJIS[bc]} ${bc.charAt(0).toUpperCase() + bc.slice(1)}`, inline: true }
        )],
        components: [new ActionRowBuilder<ButtonBuilder>().addComponents(
          CHOICES.map(c => new ButtonBuilder().setCustomId(`rps_done_${c}`).setLabel(`${EMOJIS[c]} ${c.charAt(0).toUpperCase() + c.slice(1)}`).setStyle(ButtonStyle.Secondary).setDisabled(true))
        )],
      });
    });
    collector.on('end', async col => { if (col.size === 0) await interaction.editReply({ content: '⏰ Time is up!', components: [] }); });
  },
};
EOF

# ---------- src/commands/fun/higherorlower.ts ----------
cat > src/commands/fun/higherorlower.ts << 'EOF'
import { ChatInputCommandInteraction, SlashCommandBuilder, ActionRowBuilder, ButtonBuilder, ButtonStyle, ComponentType, EmbedBuilder } from 'discord.js';
import { ensureUser, incrementStat, addPoints, updateIfHigher } from '../../database/db';
const PTS = 5;
const rnd = () => Math.floor(Math.random() * 100) + 1;
module.exports = {
  data: new SlashCommandBuilder().setName('higherorlower').setDescription('Guess if the next number is higher or lower!'),
  async execute(interaction: ChatInputCommandInteraction) {
    ensureUser(interaction.user.id, interaction.user.username);
    let current = rnd(), score = 0, playing = true;
    const mkEmbed = (status: 'playing' | 'correct' | 'wrong', next?: number) => {
      const title = status === 'playing' ? '🎯 Higher or Lower' : status === 'correct' ? '✅ Correct!' : '❌ Wrong!';
      const color = status === 'playing' ? 0x5865f2 : status === 'correct' ? 0x57f287 : 0xed4245;
      const desc  = status === 'playing'
        ? `Current: **${current}**\nHigher or lower?\n+${PTS} pts per correct guess!`
        : status === 'correct'
        ? `Was **${next}**! New number: **${next}**\nScore: **${score}** (+${PTS} pts)`
        : `Was **${next}**\nFinal Score: **${score}**`;
      return new EmbedBuilder().setTitle(title).setColor(color).setDescription(desc);
    };
    const mkBtns = (disabled: boolean) => new ActionRowBuilder<ButtonBuilder>().addComponents(
      new ButtonBuilder().setCustomId('hol_higher').setLabel('⬆️ Higher').setStyle(ButtonStyle.Success).setDisabled(disabled),
      new ButtonBuilder().setCustomId('hol_lower').setLabel('⬇️ Lower').setStyle(ButtonStyle.Danger).setDisabled(disabled)
    );
    const response = await interaction.reply({ embeds: [mkEmbed('playing')], components: [mkBtns(false)], fetchReply: true });
    const collector = response.createMessageComponentCollector({ componentType: ComponentType.Button, time: 60000 });
    collector.on('collect', async btn => {
      if (btn.user.id !== interaction.user.id) { await btn.reply({ flags: 64, content: '❌ This is not your game!' }); return; }
      const guess = btn.customId === 'hol_higher' ? 'higher' : 'lower';
      const next = rnd();
      const correct = (guess === 'higher' && next >= current) || (guess === 'lower' && next <= current);
      if (correct) { score++; current = next; addPoints(interaction.user.id, PTS); await btn.update({ embeds: [mkEmbed('correct', next)], components: [mkBtns(false)] }); }
      else { playing = false; incrementStat(interaction.user.id, 'hol_total_games'); updateIfHigher(interaction.user.id, 'hol_best_streak', score); await btn.update({ embeds: [mkEmbed('wrong', next)], components: [mkBtns(true)] }); collector.stop(); }
    });
    collector.on('end', async (_, reason) => {
      if (reason === 'time' && playing) { incrementStat(interaction.user.id, 'hol_total_games'); updateIfHigher(interaction.user.id, 'hol_best_streak', score); await interaction.editReply({ content: `⏰ Time is up! Final score: **${score}**`, components: [] }); }
    });
  },
};
EOF

# ---------- src/commands/fun/hangman.ts ----------
cat > src/commands/fun/hangman.ts << 'EOF'
import { ChatInputCommandInteraction, SlashCommandBuilder, ActionRowBuilder, ButtonBuilder, ButtonStyle, ComponentType, EmbedBuilder } from 'discord.js';
import fetch from 'node-fetch';
import { ensureUser, incrementStat, addPoints } from '../../database/db';
const FALLBACK = ['javascript','typescript','discord','hangman','programming','elephant','giraffe','penguin','dolphin','cheetah','mountain','volcano','glacier','canyon','desert','guitar','trumpet','violin','piano','castle'];
async function fetchRandomWord(): Promise<string> {
  try {
    const r = await fetch('https://random-word-api.herokuapp.com/word?number=1');
    if (!r.ok) throw new Error();
    const w = (await r.json() as string[])[0].toLowerCase();
    if (!/^[a-pr-z]{4,10}$/.test(w)) throw new Error();
    const d = await fetch(`https://api.dictionaryapi.dev/api/v2/entries/en/${w}`);
    if (!d.ok) throw new Error();
    return w;
  } catch { return FALLBACK[Math.floor(Math.random() * FALLBACK.length)]; }
}
async function fetchDefinition(word: string): Promise<string> {
  try { const r = await fetch(`https://api.dictionaryapi.dev/api/v2/entries/en/${word}`); if (!r.ok) return ''; const d = await r.json() as any[]; return d?.[0]?.meanings?.[0]?.definitions?.[0]?.definition ?? ''; } catch { return ''; }
}
const STAGES = [
  '```\n  +---+\n  |   |\n      |\n      |\n      |\n      |\n=========```',
  '```\n  +---+\n  |   |\n  O   |\n      |\n      |\n      |\n=========```',
  '```\n  +---+\n  |   |\n  O   |\n  |   |\n      |\n      |\n=========```',
  '```\n  +---+\n  |   |\n  O   |\n /|   |\n      |\n      |\n=========```',
  '```\n  +---+\n  |   |\n  O   |\n /|\\  |\n      |\n      |\n=========```',
  '```\n  +---+\n  |   |\n  O   |\n /|\\  |\n /    |\n      |\n=========```',
  '```\n  +---+\n  |   |\n  O   |\n /|\\  |\n / \\  |\n      |\n=========```',
];
const ROWS = [['a','b','c','d','e'],['f','g','h','i','j'],['k','l','m','n','o'],['p','r','s','t','u'],['v','w','x','y','z']];
const WIN_PTS = 50;
function mkEmbed(word: string, guessed: Set<string>, wrong: string[], status: 'playing'|'won'|'lost', def: string): EmbedBuilder {
  const display = word.split('').map(l => guessed.has(l) ? `**${l.toUpperCase()}**` : '\\_').join(' ');
  const wrongDisplay = wrong.length > 0 ? wrong.join(', ').toUpperCase() : 'None';
  const color = status === 'won' ? 0x57f287 : status === 'lost' ? 0xed4245 : 0x5865f2;
  const title = status === 'won' ? `🎉 You won! (+${WIN_PTS} pts)` : status === 'lost' ? '💀 Game over!' : '🎮 Hangman';
  const e = new EmbedBuilder().setTitle(title).setColor(color)
    .addFields({ name: 'Word', value: display }, { name: 'Wrong Guesses', value: `${wrongDisplay} (${wrong.length}/6)` }, { name: 'Gallows', value: STAGES[wrong.length] });
  if (status !== 'playing') { e.addFields({ name: 'The word was', value: word.toUpperCase() }); if (def) e.addFields({ name: 'Definition', value: def }); }
  return e;
}
function mkBtns(guessed: Set<string>, disabled: boolean) {
  return ROWS.map(chunk => new ActionRowBuilder<ButtonBuilder>().addComponents(
    chunk.map(l => new ButtonBuilder().setCustomId(`hangman_${l}`).setLabel(l.toUpperCase()).setStyle(ButtonStyle.Secondary).setDisabled(disabled || guessed.has(l)))
  ));
}
module.exports = {
  data: new SlashCommandBuilder().setName('hangman').setDescription('Play Hangman with a random dictionary word!'),
  async execute(interaction: ChatInputCommandInteraction) {
    await interaction.deferReply();
    ensureUser(interaction.user.id, interaction.user.username);
    const word = await fetchRandomWord();
    const def = await fetchDefinition(word);
    const guessed = new Set<string>();
    const wrong: string[] = [];
    const response = await interaction.editReply({ embeds: [mkEmbed(word, guessed, wrong, 'playing', def)], components: mkBtns(guessed, false) });
    const collector = response.createMessageComponentCollector({ componentType: ComponentType.Button, time: 300000 });
    collector.on('collect', async btn => {
      if (btn.user.id !== interaction.user.id) { await btn.reply({ flags: 64, content: '❌ This is not your game!' }); return; }
      const letter = btn.customId.replace('hangman_', '');
      guessed.add(letter);
      if (!word.includes(letter)) wrong.push(letter);
      const won = word.split('').every(l => guessed.has(l));
      const lost = wrong.length >= 6;
      const status = won ? 'won' : lost ? 'lost' : 'playing';
      if (won)       { incrementStat(interaction.user.id, 'hangman_wins');   addPoints(interaction.user.id, WIN_PTS); }
      else if (lost) { incrementStat(interaction.user.id, 'hangman_losses'); }
      await btn.update({ embeds: [mkEmbed(word, guessed, wrong, status, def)], components: mkBtns(guessed, won || lost) });
      if (won || lost) collector.stop();
    });
    collector.on('end', async (_, reason) => {
      if (reason === 'time') {
        incrementStat(interaction.user.id, 'hangman_losses');
        await interaction.editReply({ embeds: [mkEmbed(word, guessed, wrong, 'lost', def).setTitle('⏰ Time is up!').addFields({ name: 'The word was', value: word.toUpperCase() })], components: mkBtns(guessed, true) });
      }
    });
  },
};
EOF

# ---------- src/commands/fun/trivia.ts ----------
cat > src/commands/fun/trivia.ts << 'EOF'
import { ChatInputCommandInteraction, SlashCommandBuilder, ActionRowBuilder, ButtonBuilder, ButtonStyle, ComponentType, EmbedBuilder } from 'discord.js';
import fetch from 'node-fetch';
import he from 'he';
import { ensureUser, incrementStat, addPoints } from '../../database/db';
const CATEGORIES = [
  { name: '🎲 Random', value: '0' }, { name: '🌍 Geography', value: '22' }, { name: '🎬 Film', value: '11' },
  { name: '🎵 Music', value: '12' }, { name: '🖥️ Computers', value: '18' }, { name: '⚽ Sports', value: '21' },
  { name: '🔬 Science & Nature', value: '17' }, { name: '📖 History', value: '23' },
  { name: '🎮 Video Games', value: '15' }, { name: '📺 Television', value: '14' },
];
interface TriviaResult { category: string; difficulty: string; question: string; correct_answer: string; incorrect_answers: string[]; }
interface TriviaResponse { response_code: number; results: TriviaResult[]; }
let sessionToken: string | null = null;
async function fetchToken(): Promise<string | null> {
  try { const r = await fetch('https://opentdb.com/api_token.php?command=request'); if (!r.ok) return null; const d = await r.json() as any; if (d.response_code !== 0) return null; console.log('✅ OpenTDB session token acquired'); return d.token; } catch { return null; }
}
async function resetToken(t: string): Promise<string | null> {
  try { const r = await fetch(`https://opentdb.com/api_token.php?command=reset&token=${t}`); if (!r.ok) return null; const d = await r.json() as any; if (d.response_code !== 0) return null; console.log('🔄 OpenTDB token reset'); return d.token; } catch { return null; }
}
async function getToken(): Promise<string | null> { if (!sessionToken) sessionToken = await fetchToken(); return sessionToken; }
async function fetchTrivia(cat: string, diff: string): Promise<TriviaResult | null> {
  try {
    const token = await getToken();
    let url = `https://opentdb.com/api.php?amount=1&type=multiple${cat !== '0' ? `&category=${cat}` : ''}${diff !== 'any' ? `&difficulty=${diff}` : ''}${token ? `&token=${token}` : ''}`;
    const r = await fetch(url); if (!r.ok) return null;
    const d = await r.json() as TriviaResponse;
    if (d.response_code === 3) { sessionToken = await fetchToken(); return fetchTrivia(cat, diff); }
    if (d.response_code === 4) { if (sessionToken) sessionToken = await resetToken(sessionToken); return fetchTrivia(cat, diff); }
    if (d.response_code !== 0 || !d.results.length) return null;
    return d.results[0];
  } catch { return null; }
}
const shuffle = <T>(arr: T[]) => { const a = [...arr]; for (let i = a.length - 1; i > 0; i--) { const j = Math.floor(Math.random() * (i + 1)); [a[i], a[j]] = [a[j], a[i]]; } return a; };
const dColor = (d: string) => d === 'easy' ? 0x57f287 : d === 'medium' ? 0xfee75c : d === 'hard' ? 0xed4245 : 0x5865f2;
const dEmoji = (d: string) => d === 'easy' ? '🟢' : d === 'medium' ? '🟡' : d === 'hard' ? '🔴' : '⚪';
const dPts   = (d: string) => d === 'easy' ? 10 : d === 'medium' ? 20 : d === 'hard' ? 40 : 10;
module.exports = {
  data: new SlashCommandBuilder().setName('trivia').setDescription('Answer a trivia question!')
    .addStringOption(o => o.setName('category').setDescription('Choose a category (default: random)').setRequired(false).addChoices(...CATEGORIES))
    .addStringOption(o => o.setName('difficulty').setDescription('Choose a difficulty (default: any)').setRequired(false)
      .addChoices({ name: '🟢 Easy', value: 'easy' }, { name: '🟡 Medium', value: 'medium' }, { name: '🔴 Hard', value: 'hard' })),
  async execute(interaction: ChatInputCommandInteraction) {
    await interaction.deferReply();
    ensureUser(interaction.user.id, interaction.user.username);
    const cat = interaction.options.getString('category') ?? '0';
    const diff = interaction.options.getString('difficulty') ?? 'any';
    const result = await fetchTrivia(cat, diff);
    if (!result) { await interaction.editReply('❌ Could not fetch a trivia question. Please try again!'); return; }
    const q = he.decode(result.question);
    const correct = he.decode(result.correct_answer);
    const answers = shuffle([correct, ...result.incorrect_answers.map(a => he.decode(a))]);
    const pts = dPts(result.difficulty);
    const diffLabel = `${dEmoji(result.difficulty)} ${result.difficulty.charAt(0).toUpperCase() + result.difficulty.slice(1)}`;
    const response = await interaction.editReply({
      embeds: [new EmbedBuilder().setTitle('🧠 Trivia Time!').setColor(dColor(result.difficulty))
        .addFields({ name: 'Category', value: he.decode(result.category) }, { name: 'Difficulty', value: diffLabel }, { name: 'Question', value: q })
        .setFooter({ text: `30 seconds! Correct = +${pts} pts` })],
      components: [new ActionRowBuilder<ButtonBuilder>().addComponents(answers.map((a, i) => new ButtonBuilder().setCustomId(`trivia_${i}`).setLabel(a).setStyle(ButtonStyle.Primary)))],
    });
    const collector = response.createMessageComponentCollector({ componentType: ComponentType.Button, time: 30000, max: 1 });
    collector.on('collect', async btn => {
      if (btn.user.id !== interaction.user.id) { await btn.reply({ flags: 64, content: '❌ This is not your question!' }); return; }
      const selected = answers[parseInt(btn.customId.replace('trivia_', ''))];
      const isCorrect = selected === correct;
      if (isCorrect) { incrementStat(interaction.user.id, 'trivia_correct'); addPoints(interaction.user.id, pts); }
      else { incrementStat(interaction.user.id, 'trivia_incorrect'); }
      await btn.update({
        embeds: [new EmbedBuilder().setTitle(isCorrect ? `✅ Correct! (+${pts} pts)` : '❌ Wrong!').setColor(isCorrect ? 0x57f287 : 0xed4245)
          .addFields({ name: 'Category', value: he.decode(result.category) }, { name: 'Difficulty', value: diffLabel }, { name: 'Question', value: q }, { name: 'Your Answer', value: selected }, { name: 'Correct Answer', value: correct })],
        components: [new ActionRowBuilder<ButtonBuilder>().addComponents(answers.map((a, i) => new ButtonBuilder().setCustomId(`trivia_r_${i}`).setLabel(a)
          .setStyle(a === correct ? ButtonStyle.Success : a === selected ? ButtonStyle.Danger : ButtonStyle.Secondary).setDisabled(true)))],
      });
      collector.stop();
    });
    collector.on('end', async (col, reason) => {
      if (reason === 'time' && col.size === 0) {
        incrementStat(interaction.user.id, 'trivia_incorrect');
        await interaction.editReply({
          embeds: [new EmbedBuilder().setTitle('⏰ Time is up!').setColor(0xed4245)
            .addFields({ name: 'Category', value: he.decode(result.category) }, { name: 'Difficulty', value: diffLabel }, { name: 'Question', value: q }, { name: 'Correct Answer', value: correct })],
          components: [new ActionRowBuilder<ButtonBuilder>().addComponents(answers.map((a, i) => new ButtonBuilder().setCustomId(`trivia_t_${i}`).setLabel(a)
            .setStyle(a === correct ? ButtonStyle.Success : ButtonStyle.Secondary).setDisabled(true)))],
        });
      }
    });
  },
};
EOF

# ---------- src/commands/fun/blackjack.ts ----------
cat > src/commands/fun/blackjack.ts << 'EOF'
import { ChatInputCommandInteraction, SlashCommandBuilder, ActionRowBuilder, ButtonBuilder, ButtonStyle, ComponentType, EmbedBuilder } from 'discord.js';
import { ensureUser, incrementStat, addPoints } from '../../database/db';
type Card = { suit: string; value: string };
const SUITS = ['♠️', '♥️', '♦️', '♣️'];
const VALUES = ['A', '2', '3', '4', '5', '6', '7', '8', '9', '10', 'J', 'Q', 'K'];
const WIN_PTS = 50, BJ_PTS = 75, TIE_PTS = 10;
const mkDeck = (): Card[] => { const d: Card[] = []; for (const s of SUITS) for (const v of VALUES) d.push({ suit: s, value: v }); return d; };
const shuffle = (deck: Card[]): Card[] => { const d = [...deck]; for (let i = d.length - 1; i > 0; i--) { const j = Math.floor(Math.random() * (i + 1)); [d[i], d[j]] = [d[j], d[i]]; } return d; };
const cVal = (c: Card) => ['J', 'Q', 'K'].includes(c.value) ? 10 : c.value === 'A' ? 11 : parseInt(c.value);
function total(hand: Card[]): number { let t = hand.reduce((s, c) => s + cVal(c), 0); let a = hand.filter(c => c.value === 'A').length; while (t > 21 && a > 0) { t -= 10; a--; } return t; }
const fmt = (hand: Card[], hide = false) => hand.map((c, i) => hide && i === 1 ? '🂠' : `${c.value}${c.suit}`).join('  ');
function mkEmbed(ph: Card[], dh: Card[], status: 'playing'|'win'|'lose'|'tie'|'blackjack'|'bust', hide = true): EmbedBuilder {
  const pt = total(ph), dt = total(dh);
  const title = status === 'playing' ? '🃏 Blackjack' : status === 'blackjack' ? `🎉 Blackjack! (+${BJ_PTS} pts)` : status === 'win' ? `✅ You win! (+${WIN_PTS} pts)` : status === 'bust' ? '💥 Bust! You lose!' : status === 'lose' ? '❌ You lose!' : `🤝 Tie! (+${TIE_PTS} pts)`;
  const color = status === 'playing' ? 0x5865f2 : status === 'blackjack' ? 0xffd700 : (status === 'win' || status === 'tie') ? 0x57f287 : 0xed4245;
  return new EmbedBuilder().setTitle(title).setColor(color).addFields({ name: `Dealer ${hide ? '' : `(${dt})`}`, value: fmt(dh, hide) }, { name: `You (${pt})`, value: fmt(ph) });
}
const mkBtns = (disabled: boolean) => new ActionRowBuilder<ButtonBuilder>().addComponents(
  new ButtonBuilder().setCustomId('bj_hit').setLabel('👆 Hit').setStyle(ButtonStyle.Success).setDisabled(disabled),
  new ButtonBuilder().setCustomId('bj_stand').setLabel('✋ Stand').setStyle(ButtonStyle.Danger).setDisabled(disabled)
);
module.exports = {
  data: new SlashCommandBuilder().setName('blackjack').setDescription('Play Blackjack against the dealer!'),
  async execute(interaction: ChatInputCommandInteraction) {
    ensureUser(interaction.user.id, interaction.user.username);
    let deck = shuffle(mkDeck());
    const player: Card[] = [deck.pop()!, deck.pop()!];
    const dealer: Card[] = [deck.pop()!, deck.pop()!];
    if (total(player) === 21) { incrementStat(interaction.user.id, 'blackjack_wins'); addPoints(interaction.user.id, BJ_PTS); await interaction.reply({ embeds: [mkEmbed(player, dealer, 'blackjack', false)], components: [mkBtns(true)] }); return; }
    const response = await interaction.reply({ embeds: [mkEmbed(player, dealer, 'playing', true)], components: [mkBtns(false)], fetchReply: true });
    const collector = response.createMessageComponentCollector({ componentType: ComponentType.Button, time: 60000 });
    collector.on('collect', async btn => {
      if (btn.user.id !== interaction.user.id) { await btn.reply({ flags: 64, content: '❌ This is not your game!' }); return; }
      if (btn.customId === 'bj_hit') {
        player.push(deck.pop()!);
        const t = total(player);
        if (t > 21) { incrementStat(interaction.user.id, 'blackjack_losses'); await btn.update({ embeds: [mkEmbed(player, dealer, 'bust', false)], components: [mkBtns(true)] }); collector.stop(); return; }
        if (t === 21) btn.customId = 'bj_stand';
        else { await btn.update({ embeds: [mkEmbed(player, dealer, 'playing', true)], components: [mkBtns(false)] }); return; }
      }
      if (btn.customId === 'bj_stand') {
        while (total(dealer) < 17) dealer.push(deck.pop()!);
        const pt = total(player), dt = total(dealer);
        let status: 'win' | 'lose' | 'tie';
        if (dt > 21 || pt > dt) status = 'win'; else if (pt < dt) status = 'lose'; else status = 'tie';
        if (status === 'win')       { incrementStat(interaction.user.id, 'blackjack_wins');   addPoints(interaction.user.id, WIN_PTS); }
        else if (status === 'lose') { incrementStat(interaction.user.id, 'blackjack_losses'); }
        else                        { incrementStat(interaction.user.id, 'blackjack_ties');   addPoints(interaction.user.id, TIE_PTS); }
        await btn.update({ embeds: [mkEmbed(player, dealer, status, false)], components: [mkBtns(true)] });
        collector.stop();
      }
    });
    collector.on('end', async (_, reason) => { if (reason === 'time') await interaction.editReply({ content: '⏰ Time is up! Game over.', components: [] }); });
  },
};
EOF

echo && echo ">> Building TypeScript..."
npm run build

echo && echo ">> Registering global slash commands..."
npx ts-node src/deploy-commands.ts

echo && echo ">> Starting bot with PM2..."
pm2 start dist/index.js --name discord-bot
pm2 save
pm2 startup

echo
echo "======================================"
echo "✅ EmpireBot is up and running!"
echo "   pm2 logs discord-bot  — view logs"
echo "   pm2 status            — check status"
echo "   pm2 restart discord-bot && pm2 save — restart"
echo "   Global commands take up to 1 hour to appear"
echo "======================================"
