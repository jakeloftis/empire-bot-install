#!/bin/bash

set -e

echo "======================================"
echo "   EmpireBot Installer"
echo "======================================"

# ---- Collect credentials ----
read -p "Enter your Discord Bot Token: " DISCORD_TOKEN
read -p "Enter your Discord Client ID: " CLIENT_ID
read -p "Enter allowed channel IDs (comma separated, no spaces): " ALLOWED_CHANNEL_IDS

# ---- System setup ----
echo ""
echo ">> Updating system..."
apt update && apt upgrade -y
apt install -y curl git build-essential sqlite3

# ---- Node.js ----
echo ""
echo ">> Installing Node.js 20..."
curl -fsSL https://deb.nodesource.com/setup_20.x | bash -
apt install -y nodejs

# ---- PM2 ----
echo ""
echo ">> Installing PM2..."
npm install -g pm2

# ---- Project scaffold ----
echo ""
echo ">> Creating project..."
mkdir -p ~/discord-bot/src/commands/utility
mkdir -p ~/discord-bot/src/commands/fun
mkdir -p ~/discord-bot/src/events
mkdir -p ~/discord-bot/src/database
mkdir -p ~/discord-bot/data
cd ~/discord-bot

# ---- package.json ----
cat > package.json << 'PKGJSON'
{
  "name": "discord-bot",
  "version": "1.0.0",
  "description": "",
  "main": "dist/index.js",
  "scripts": {
    "build": "tsc",
    "start": "node dist/index.js",
    "dev": "ts-node src/index.ts"
  },
  "keywords": [],
  "author": "",
  "license": "ISC",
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
PKGJSON

# ---- tsconfig.json ----
cat > tsconfig.json << 'TSCJSON'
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
TSCJSON

# ---- .gitignore ----
cat > .gitignore << 'GITIGNORE'
node_modules/
dist/
.env
data/
GITIGNORE

# ---- .env ----
cat > .env << ENVFILE
DISCORD_TOKEN=$DISCORD_TOKEN
CLIENT_ID=$CLIENT_ID
ALLOWED_CHANNEL_IDS=$ALLOWED_CHANNEL_IDS
ENVFILE

# ---- Install dependencies ----
echo ""
echo ">> Installing dependencies..."
npm install

# ---- src/database/db.ts ----
cat > src/database/db.ts << 'DBTS'
import Database from 'better-sqlite3';
import path from 'path';

const db = new Database(path.join(__dirname, '../../data/bot.db'));

db.pragma('journal_mode = WAL');

db.exec(`
  CREATE TABLE IF NOT EXISTS users (
    user_id     TEXT PRIMARY KEY,
    username    TEXT NOT NULL,
    points      INTEGER DEFAULT 0,
    hangman_wins   INTEGER DEFAULT 0,
    hangman_losses INTEGER DEFAULT 0,
    trivia_correct   INTEGER DEFAULT 0,
    trivia_incorrect INTEGER DEFAULT 0,
    blackjack_wins   INTEGER DEFAULT 0,
    blackjack_losses INTEGER DEFAULT 0,
    blackjack_ties   INTEGER DEFAULT 0,
    slotmachine_spins    INTEGER DEFAULT 0,
    slotmachine_jackpots INTEGER DEFAULT 0,
    slotmachine_points   INTEGER DEFAULT 0,
    rps_wins   INTEGER DEFAULT 0,
    rps_losses INTEGER DEFAULT 0,
    rps_ties   INTEGER DEFAULT 0,
    hol_best_streak INTEGER DEFAULT 0,
    hol_total_games INTEGER DEFAULT 0,
    coinflip_heads INTEGER DEFAULT 0,
    coinflip_tails INTEGER DEFAULT 0,
    created_at  TEXT DEFAULT (datetime('now')),
    updated_at  TEXT DEFAULT (datetime('now'))
  )
`);

export function ensureUser(userId: string, username: string): void {
  db.prepare(`
    INSERT INTO users (user_id, username)
    VALUES (?, ?)
    ON CONFLICT(user_id) DO UPDATE SET username = excluded.username, updated_at = datetime('now')
  `).run(userId, username);
}

export function getUser(userId: string): any {
  return db.prepare('SELECT * FROM users WHERE user_id = ?').get(userId);
}

export function addPoints(userId: string, points: number): void {
  db.prepare(`
    UPDATE users SET points = points + ?, updated_at = datetime('now') WHERE user_id = ?
  `).run(points, userId);
}

export function incrementStat(userId: string, stat: string, amount: number = 1): void {
  db.prepare(`
    UPDATE users SET ${stat} = ${stat} + ?, updated_at = datetime('now') WHERE user_id = ?
  `).run(amount, userId);
}

export function updateIfHigher(userId: string, stat: string, value: number): void {
  db.prepare(`
    UPDATE users SET ${stat} = MAX(${stat}, ?), updated_at = datetime('now') WHERE user_id = ?
  `).run(value, userId);
}

export function getLeaderboard(limit: number = 10): any[] {
  return db.prepare(`
    SELECT * FROM users ORDER BY points DESC LIMIT ?
  `).all(limit);
}

export default db;
DBTS

# ---- src/index.ts ----
cat > src/index.ts << 'INDEXTS'
import { Client, Collection, GatewayIntentBits } from 'discord.js';
import * as dotenv from 'dotenv';
import * as fs from 'fs';
import * as path from 'path';

dotenv.config();

interface BotClient extends Client {
  commands: Collection<string, any>;
}

const client = new Client({
  intents: [
    GatewayIntentBits.Guilds,
    GatewayIntentBits.GuildMessages,
    GatewayIntentBits.MessageContent,
    GatewayIntentBits.GuildMembers,
  ],
}) as BotClient;

client.commands = new Collection();

const commandFolders = fs.readdirSync(path.join(__dirname, 'commands'));
for (const folder of commandFolders) {
  const commandFiles = fs
    .readdirSync(path.join(__dirname, 'commands', folder))
    .filter((file) => file.endsWith('.ts') || file.endsWith('.js'));
  for (const file of commandFiles) {
    const command = require(path.join(__dirname, 'commands', folder, file));
    if ('data' in command && 'execute' in command) {
      client.commands.set(command.data.name, command);
    }
  }
}

const eventFiles = fs
  .readdirSync(path.join(__dirname, 'events'))
  .filter((file) => file.endsWith('.ts') || file.endsWith('.js'));
for (const file of eventFiles) {
  const event = require(path.join(__dirname, 'events', file));
  if (event.once) {
    client.once(event.name, (...args: any[]) => event.execute(...args));
  } else {
    client.on(event.name, (...args: any[]) => event.execute(...args));
  }
}

client.login(process.env.DISCORD_TOKEN);
INDEXTS

# ---- src/events/ready.ts ----
cat > src/events/ready.ts << 'READYTS'
import { Client, Events } from 'discord.js';

module.exports = {
  name: Events.ClientReady,
  once: true,
  execute(client: Client) {
    console.log(`✅ Logged in as ${client.user?.tag}`);
  },
};
READYTS

# ---- src/events/interactionCreate.ts ----
cat > src/events/interactionCreate.ts << 'INTERACTIONTS'
import { Events, Interaction } from 'discord.js';

const ALLOWED_CHANNEL_IDS = (process.env.ALLOWED_CHANNEL_IDS ?? '')
  .split(',')
  .map((id) => id.trim())
  .filter((id) => id.length > 0);

module.exports = {
  name: Events.InteractionCreate,
  async execute(interaction: Interaction) {
    if (!interaction.isChatInputCommand()) return;

    if (ALLOWED_CHANNEL_IDS.length > 0) {
      if (!ALLOWED_CHANNEL_IDS.includes(interaction.channelId)) {
        const channelMentions = ALLOWED_CHANNEL_IDS.map((id) => `<#${id}>`).join(', ');
        await interaction.reply({
          content: `❌ Commands can only be used in: ${channelMentions}`,
          flags: 64,
        });
        return;
      }
    }

    const client = interaction.client as any;
    const command = client.commands.get(interaction.commandName);

    if (!command) {
      console.error(`No command matching ${interaction.commandName}`);
      return;
    }

    try {
      await command.execute(interaction);
    } catch (error) {
      console.error(error);
      if (interaction.replied || interaction.deferred) {
        await interaction.followUp({ content: 'There was an error executing this command!', flags: 64 });
      } else {
        await interaction.reply({ content: 'There was an error executing this command!', flags: 64 });
      }
    }
  },
};
INTERACTIONTS

# ---- src/deploy-commands.ts ----
cat > src/deploy-commands.ts << 'DEPLOYTS'
import { REST, Routes } from 'discord.js';
import * as dotenv from 'dotenv';
import * as fs from 'fs';
import * as path from 'path';

dotenv.config();

const commands: any[] = [];
const commandFolders = fs.readdirSync(path.join(__dirname, 'commands'));

for (const folder of commandFolders) {
  const commandFiles = fs
    .readdirSync(path.join(__dirname, 'commands', folder))
    .filter((file) => file.endsWith('.ts') || file.endsWith('.js'));
  for (const file of commandFiles) {
    const command = require(path.join(__dirname, 'commands', folder, file));
    if ('data' in command) commands.push(command.data.toJSON());
  }
}

const rest = new REST().setToken(process.env.DISCORD_TOKEN!);

(async () => {
  console.log(`Registering ${commands.length} slash command(s) globally...`);
  await rest.put(
    Routes.applicationCommands(process.env.CLIENT_ID!),
    { body: commands }
  );
  console.log('✅ Global commands registered successfully!');
})();
DEPLOYTS

# ---- src/commands/utility/ping.ts ----
cat > src/commands/utility/ping.ts << 'PINGTS'
import { ChatInputCommandInteraction, SlashCommandBuilder } from 'discord.js';

module.exports = {
  data: new SlashCommandBuilder()
    .setName('ping')
    .setDescription('Replies with Pong and latency info'),
  async execute(interaction: ChatInputCommandInteraction) {
    const sent = await interaction.reply({ content: 'Pinging...', fetchReply: true });
    const latency = sent.createdTimestamp - interaction.createdTimestamp;
    await interaction.editReply(`🏓 Pong! Latency: **${latency}ms** | API: **${interaction.client.ws.ping}ms**`);
  },
};
PINGTS

# ---- src/commands/utility/help.ts ----
cat > src/commands/utility/help.ts << 'HELPTS'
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
  data: new SlashCommandBuilder()
    .setName('help')
    .setDescription('Show all available commands'),
  async execute(interaction: ChatInputCommandInteraction) {
    const categories = [...new Set(COMMANDS.map((c) => c.category))];
    const embed = new EmbedBuilder()
      .setTitle('📋 Help — All Commands')
      .setColor(0x5865f2)
      .setDescription('Here are all available commands:');
    for (const category of categories) {
      const cmds = COMMANDS.filter((c) => c.category === category);
      embed.addFields({ name: category, value: cmds.map((c) => `**${c.name}** — ${c.description}`).join('\n') });
    }
    await interaction.reply({ embeds: [embed], flags: 64 });
  },
};
HELPTS

# ---- src/commands/utility/weather.ts ----
cat > src/commands/utility/weather.ts << 'WEATHERTS'
import { ChatInputCommandInteraction, SlashCommandBuilder, EmbedBuilder } from 'discord.js';
import fetch from 'node-fetch';

async function getCoordinates(city: string): Promise<{ lat: number; lon: number; name: string; country: string } | null> {
  try {
    const res  = await fetch(`https://geocoding-api.open-meteo.com/v1/search?name=${encodeURIComponent(city)}&count=1`);
    if (!res.ok) return null;
    const data = await res.json() as any;
    if (!data.results || data.results.length === 0) return null;
    const { latitude, longitude, name, country } = data.results[0];
    return { lat: latitude, lon: longitude, name, country };
  } catch { return null; }
}

async function getWeather(lat: number, lon: number): Promise<any | null> {
  try {
    const url = `https://api.open-meteo.com/v1/forecast?latitude=${lat}&longitude=${lon}&current=temperature_2m,relative_humidity_2m,wind_speed_10m,weather_code&wind_speed_unit=mph&temperature_unit=celsius`;
    const res = await fetch(url);
    if (!res.ok) return null;
    return await res.json();
  } catch { return null; }
}

function weatherDescription(code: number): { description: string; emoji: string } {
  if (code === 0)  return { description: 'Clear sky',           emoji: '☀️'  };
  if (code <= 2)   return { description: 'Partly cloudy',       emoji: '⛅'  };
  if (code === 3)  return { description: 'Overcast',            emoji: '☁️'  };
  if (code <= 49)  return { description: 'Foggy',               emoji: '🌫️' };
  if (code <= 59)  return { description: 'Drizzle',             emoji: '🌦️' };
  if (code <= 69)  return { description: 'Rain',                emoji: '🌧️' };
  if (code <= 79)  return { description: 'Snow',                emoji: '❄️'  };
  if (code <= 82)  return { description: 'Rain showers',        emoji: '🌧️' };
  if (code <= 86)  return { description: 'Snow showers',        emoji: '🌨️' };
  if (code === 95) return { description: 'Thunderstorm',        emoji: '⛈️'  };
  if (code <= 99)  return { description: 'Thunderstorm + hail', emoji: '⛈️'  };
  return { description: 'Unknown', emoji: '🌡️' };
}

module.exports = {
  data: new SlashCommandBuilder()
    .setName('weather')
    .setDescription('Get the current weather for any city or ZIP code!')
    .addStringOption((option) =>
      option.setName('location').setDescription('Enter a city name (e.g. London) or US ZIP code (e.g. 75080)').setRequired(true)
    ),
  async execute(interaction: ChatInputCommandInteraction) {
    await interaction.deferReply();
    const location    = interaction.options.getString('location', true);
    const coordinates = await getCoordinates(location);
    if (!coordinates) { await interaction.editReply(`❌ Could not find **${location}**. Try a city name or US ZIP code.`); return; }
    const weather = await getWeather(coordinates.lat, coordinates.lon);
    if (!weather) { await interaction.editReply('❌ Could not fetch weather data. Please try again!'); return; }
    const current = weather.current;
    const { description, emoji } = weatherDescription(current.weather_code);
    const tempC = current.temperature_2m;
    const tempF = ((tempC * 9) / 5 + 32).toFixed(1);
    const embed = new EmbedBuilder()
      .setTitle(`${emoji} Weather in ${coordinates.name}, ${coordinates.country}`)
      .setColor(0x5865f2)
      .addFields(
        { name: 'Condition',   value: description,                         inline: true },
        { name: 'Temperature', value: `${tempC}°C / ${tempF}°F`,          inline: true },
        { name: 'Humidity',    value: `${current.relative_humidity_2m}%`, inline: true },
        { name: 'Wind Speed',  value: `${current.wind_speed_10m} mph`,    inline: true }
      )
      .setFooter({ text: 'Powered by Open-Meteo' });
    await interaction.editReply({ embeds: [embed] });
  },
};
WEATHERTS

# ---- src/commands/utility/balance.ts ----
cat > src/commands/utility/balance.ts << 'BALANCETS'
import { ChatInputCommandInteraction, SlashCommandBuilder, EmbedBuilder } from 'discord.js';
import { ensureUser, getUser } from '../../database/db';

module.exports = {
  data: new SlashCommandBuilder()
    .setName('balance')
    .setDescription('Check your points balance and stats!')
    .addUserOption((option) =>
      option.setName('user').setDescription("Check another user's balance (default: yourself)").setRequired(false)
    ),
  async execute(interaction: ChatInputCommandInteraction) {
    const target = interaction.options.getUser('user') ?? interaction.user;
    ensureUser(target.id, target.username);
    const data = getUser(target.id);
    const embed = new EmbedBuilder()
      .setTitle(`📊 Stats for ${target.username}`)
      .setColor(0x5865f2)
      .setThumbnail(target.displayAvatarURL())
      .addFields(
        { name: '💰 Total Points', value: `${data.points}`,                                                                                                 inline: false },
        { name: '🎮 Hangman',      value: `Wins: ${data.hangman_wins} | Losses: ${data.hangman_losses}`,                                                    inline: true  },
        { name: '🧠 Trivia',       value: `Correct: ${data.trivia_correct} | Wrong: ${data.trivia_incorrect}`,                                             inline: true  },
        { name: '🃏 Blackjack',    value: `Wins: ${data.blackjack_wins} | Losses: ${data.blackjack_losses} | Ties: ${data.blackjack_ties}`,                inline: true  },
        { name: '🎰 Slot Machine', value: `Spins: ${data.slotmachine_spins} | Jackpots: ${data.slotmachine_jackpots} | Points: ${data.slotmachine_points}`, inline: true },
        { name: '🪨 RPS',          value: `Wins: ${data.rps_wins} | Losses: ${data.rps_losses} | Ties: ${data.rps_ties}`,                                 inline: true  },
        { name: '🎯 Higher/Lower', value: `Games: ${data.hol_total_games} | Best Streak: ${data.hol_best_streak}`,                                        inline: true  },
        { name: '🪙 Coin Flip',    value: `Heads: ${data.coinflip_heads} | Tails: ${data.coinflip_tails}`,                                                inline: true  }
      );
    await interaction.reply({ embeds: [embed] });
  },
};
BALANCETS

# ---- src/commands/utility/leaderboard.ts ----
cat > src/commands/utility/leaderboard.ts << 'LEADERBOARDTS'
import { ChatInputCommandInteraction, SlashCommandBuilder, EmbedBuilder } from 'discord.js';
import { getLeaderboard } from '../../database/db';

const MEDALS = ['🥇', '🥈', '🥉'];

module.exports = {
  data: new SlashCommandBuilder()
    .setName('leaderboard')
    .setDescription('See the top 10 players by points!'),
  async execute(interaction: ChatInputCommandInteraction) {
    const top = getLeaderboard(10);
    if (top.length === 0) { await interaction.reply('No players on the leaderboard yet. Start playing some games!'); return; }
    const rows = top.map((user, index) => {
      const medal = MEDALS[index] ?? `**#${index + 1}**`;
      return `${medal} **${user.username}** — ${user.points} points`;
    });
    const embed = new EmbedBuilder()
      .setTitle('🏆 Leaderboard — Top Players')
      .setColor(0xffd700)
      .setDescription(rows.join('\n'));
    await interaction.reply({ embeds: [embed] });
  },
};
LEADERBOARDTS

# ---- src/commands/fun/coinflip.ts ----
cat > src/commands/fun/coinflip.ts << 'COINFLIPPTS'
import { ChatInputCommandInteraction, SlashCommandBuilder, EmbedBuilder } from 'discord.js';
import { ensureUser, incrementStat } from '../../database/db';

module.exports = {
  data: new SlashCommandBuilder()
    .setName('coinflip')
    .setDescription('Flip a coin!'),
  async execute(interaction: ChatInputCommandInteraction) {
    ensureUser(interaction.user.id, interaction.user.username);
    const result = Math.random() < 0.5 ? 'Heads' : 'Tails';
    const emoji  = result === 'Heads' ? '🪙' : '🟤';
    if (result === 'Heads') { incrementStat(interaction.user.id, 'coinflip_heads'); }
    else                    { incrementStat(interaction.user.id, 'coinflip_tails'); }
    const embed = new EmbedBuilder()
      .setTitle('🪙 Coin Flip')
      .setDescription(`${emoji} **${result}!**`)
      .setColor(0xfee75c);
    await interaction.reply({ embeds: [embed] });
  },
};
COINFLIPPTS

# ---- src/commands/fun/roll.ts ----
cat > src/commands/fun/roll.ts << 'ROLLTS'
import { ChatInputCommandInteraction, SlashCommandBuilder, EmbedBuilder } from 'discord.js';

module.exports = {
  data: new SlashCommandBuilder()
    .setName('roll')
    .setDescription('Roll a dice!')
    .addIntegerOption((option) =>
      option.setName('sides').setDescription('Number of sides on the dice (default: 6)').setRequired(false).setMinValue(2).setMaxValue(1000)
    ),
  async execute(interaction: ChatInputCommandInteraction) {
    const sides  = interaction.options.getInteger('sides') ?? 6;
    const result = Math.floor(Math.random() * sides) + 1;
    const embed  = new EmbedBuilder()
      .setTitle('🎲 Dice Roll')
      .setDescription(`You rolled a **${result}** on a **d${sides}**!`)
      .setColor(0x5865f2);
    await interaction.reply({ embeds: [embed] });
  },
};
ROLLTS

# ---- src/commands/fun/meme.ts ----
cat > src/commands/fun/meme.ts << 'MEMETS'
import { ChatInputCommandInteraction, SlashCommandBuilder, EmbedBuilder } from 'discord.js';
import fetch from 'node-fetch';

async function fetchSafeMeme(): Promise<any | null> {
  const MAX_RETRIES = 5;
  for (let i = 0; i < MAX_RETRIES; i++) {
    try {
      const res  = await fetch('https://meme-api.com/gimme');
      if (!res.ok) return null;
      const data = await res.json() as any;
      if (data.nsfw) continue;
      return data;
    } catch { return null; }
  }
  return null;
}

module.exports = {
  data: new SlashCommandBuilder()
    .setName('meme')
    .setDescription('Fetch a random meme!'),
  async execute(interaction: ChatInputCommandInteraction) {
    await interaction.deferReply();
    const data = await fetchSafeMeme();
    if (!data) { await interaction.editReply('❌ Could not fetch a meme. Please try again!'); return; }
    const embed = new EmbedBuilder()
      .setTitle(data.title)
      .setImage(data.url)
      .setColor(0xff4500)
      .setFooter({ text: `👍 ${data.ups} • r/${data.subreddit}` })
      .setURL(data.postLink);
    await interaction.editReply({ embeds: [embed] });
  },
};
MEMETS

# ---- src/commands/fun/slotmachine.ts ----
cat > src/commands/fun/slotmachine.ts << 'SLOTTS'
import { ChatInputCommandInteraction, SlashCommandBuilder, EmbedBuilder } from 'discord.js';
import { ensureUser, incrementStat, addPoints } from '../../database/db';

const SYMBOLS = ['🍒', '🍋', '🍊', '🍇', '⭐', '💎'];
const PAYOUTS: Record<string, number> = {
  '💎💎💎': 100, '⭐⭐⭐': 50, '🍇🍇🍇': 20, '🍊🍊🍊': 15, '🍋🍋🍋': 10, '🍒🍒🍒': 5,
};

function spin(): string[] {
  return [0, 1, 2].map(() => SYMBOLS[Math.floor(Math.random() * SYMBOLS.length)]);
}

module.exports = {
  data: new SlashCommandBuilder()
    .setName('slotmachine')
    .setDescription('Spin the slot machine!'),
  async execute(interaction: ChatInputCommandInteraction) {
    ensureUser(interaction.user.id, interaction.user.username);
    const reels    = spin();
    const display  = reels.join(' | ');
    const key      = reels.join('');
    const payout   = PAYOUTS[key] ?? 0;
    const allMatch = reels[0] === reels[1] && reels[1] === reels[2];
    const twoMatch = reels[0] === reels[1] || reels[1] === reels[2] || reels[0] === reels[2];
    incrementStat(interaction.user.id, 'slotmachine_spins');
    let title: string; let color: number; let result: string;
    if (allMatch && payout > 0) {
      title = '🎰 JACKPOT!'; color = 0xffd700; result = `💰 You won **${payout} points**!`;
      incrementStat(interaction.user.id, 'slotmachine_jackpots');
      incrementStat(interaction.user.id, 'slotmachine_points', payout);
      addPoints(interaction.user.id, payout);
    } else if (twoMatch) {
      title = '🎰 So close!'; color = 0xfee75c; result = '😅 Two of a kind — no payout this time!';
    } else {
      title = '🎰 Slot Machine'; color = 0xed4245; result = '😢 No match — better luck next time!';
    }
    const embed = new EmbedBuilder()
      .setTitle(title).setColor(color)
      .addFields({ name: 'Reels', value: display }, { name: 'Result', value: result })
      .setFooter({ text: '💎💎💎 = 100pts | ⭐⭐⭐ = 50pts | 🍇🍇🍇 = 20pts | 🍊🍊🍊 = 15pts | 🍋🍋🍋 = 10pts | 🍒🍒🍒 = 5pts' });
    await interaction.reply({ embeds: [embed] });
  },
};
SLOTTS

# ---- src/commands/fun/rockpaperscissors.ts ----
cat > src/commands/fun/rockpaperscissors.ts << 'RPSTS'
import { ChatInputCommandInteraction, SlashCommandBuilder, ActionRowBuilder, ButtonBuilder, ButtonStyle, ComponentType, EmbedBuilder } from 'discord.js';
import { ensureUser, incrementStat, addPoints } from '../../database/db';

type Choice = 'rock' | 'paper' | 'scissors';
const CHOICES: Choice[] = ['rock', 'paper', 'scissors'];
const EMOJIS: Record<Choice, string> = { rock: '🪨', paper: '📄', scissors: '✂️' };
const WIN_POINTS = 10;
const TIE_POINTS = 3;

function getResult(player: Choice, bot: Choice): 'win' | 'lose' | 'tie' {
  if (player === bot) return 'tie';
  if ((player === 'rock' && bot === 'scissors') || (player === 'paper' && bot === 'rock') || (player === 'scissors' && bot === 'paper')) return 'win';
  return 'lose';
}

module.exports = {
  data: new SlashCommandBuilder().setName('rockpaperscissors').setDescription('Play Rock Paper Scissors against the bot!'),
  async execute(interaction: ChatInputCommandInteraction) {
    ensureUser(interaction.user.id, interaction.user.username);
    const row = new ActionRowBuilder<ButtonBuilder>().addComponents(
      CHOICES.map((choice) => new ButtonBuilder().setCustomId(`rps_${choice}`).setLabel(`${EMOJIS[choice]} ${choice.charAt(0).toUpperCase() + choice.slice(1)}`).setStyle(ButtonStyle.Primary))
    );
    const response = await interaction.reply({ embeds: [new EmbedBuilder().setTitle('🪨 Rock Paper Scissors').setDescription('Choose your move!').setColor(0x5865f2)], components: [row], fetchReply: true });
    const collector = response.createMessageComponentCollector({ componentType: ComponentType.Button, time: 30 * 1000, max: 1 });
    collector.on('collect', async (btn) => {
      if (btn.user.id !== interaction.user.id) { await btn.reply({ flags: 64, content: '❌ This is not your game!' }); return; }
      const playerChoice = btn.customId.replace('rps_', '') as Choice;
      const botChoice    = CHOICES[Math.floor(Math.random() * CHOICES.length)];
      const result       = getResult(playerChoice, botChoice);
      if      (result === 'win')  { incrementStat(interaction.user.id, 'rps_wins');   addPoints(interaction.user.id, WIN_POINTS); }
      else if (result === 'lose') { incrementStat(interaction.user.id, 'rps_losses'); }
      else                        { incrementStat(interaction.user.id, 'rps_ties');   addPoints(interaction.user.id, TIE_POINTS); }
      let title: string; let color: number;
      if      (result === 'win')  { title = `🎉 You win! (+${WIN_POINTS} points)`; color = 0x57f287; }
      else if (result === 'lose') { title = '💀 You lose!';                        color = 0xed4245; }
      else                        { title = `🤝 It's a tie! (+${TIE_POINTS} points)`; color = 0xfee75c; }
      await btn.update({
        embeds: [new EmbedBuilder().setTitle(title).setColor(color).addFields(
          { name: 'Your Move',  value: `${EMOJIS[playerChoice]} ${playerChoice.charAt(0).toUpperCase() + playerChoice.slice(1)}`, inline: true },
          { name: "Bot's Move", value: `${EMOJIS[botChoice]} ${botChoice.charAt(0).toUpperCase() + botChoice.slice(1)}`,          inline: true }
        )],
        components: [new ActionRowBuilder<ButtonBuilder>().addComponents(
          CHOICES.map((choice) => new ButtonBuilder().setCustomId(`rps_done_${choice}`).setLabel(`${EMOJIS[choice]} ${choice.charAt(0).toUpperCase() + choice.slice(1)}`).setStyle(ButtonStyle.Secondary).setDisabled(true))
        )],
      });
    });
    collector.on('end', async (collected) => { if (collected.size === 0) await interaction.editReply({ content: '⏰ Time is up!', components: [] }); });
  },
};
RPSTS

# ---- src/commands/fun/higherorlower.ts ----
cat > src/commands/fun/higherorlower.ts << 'HOLTS'
import { ChatInputCommandInteraction, SlashCommandBuilder, ActionRowBuilder, ButtonBuilder, ButtonStyle, ComponentType, EmbedBuilder } from 'discord.js';
import { ensureUser, incrementStat, addPoints, updateIfHigher } from '../../database/db';

const POINTS_PER_CORRECT = 5;

function randomNumber(): number { return Math.floor(Math.random() * 100) + 1; }

module.exports = {
  data: new SlashCommandBuilder().setName('higherorlower').setDescription('Guess if the next number is higher or lower!'),
  async execute(interaction: ChatInputCommandInteraction) {
    ensureUser(interaction.user.id, interaction.user.username);
    let current = randomNumber(); let score = 0; let playing = true;
    const buildEmbed = (status: 'playing' | 'correct' | 'wrong', next?: number) => {
      let title: string; let color: number; let description: string;
      if      (status === 'playing') { title = '🎯 Higher or Lower'; color = 0x5865f2; description = `The current number is **${current}**.\nWill the next number be higher or lower?\n\n+${POINTS_PER_CORRECT} points per correct guess!`; }
      else if (status === 'correct') { title = '✅ Correct!';         color = 0x57f287; description = `The next number was **${next}**!\nCurrent number is now **${next}**.\nScore: **${score}** (+${POINTS_PER_CORRECT} points)`; }
      else                           { title = '❌ Wrong!';           color = 0xed4245; description = `The next number was **${next}**.\nFinal Score: **${score}**`; }
      return new EmbedBuilder().setTitle(title).setColor(color).setDescription(description);
    };
    const buildButtons = (disabled: boolean) => new ActionRowBuilder<ButtonBuilder>().addComponents(
      new ButtonBuilder().setCustomId('hol_higher').setLabel('⬆️ Higher').setStyle(ButtonStyle.Success).setDisabled(disabled),
      new ButtonBuilder().setCustomId('hol_lower').setLabel('⬇️ Lower').setStyle(ButtonStyle.Danger).setDisabled(disabled)
    );
    const response = await interaction.reply({ embeds: [buildEmbed('playing')], components: [buildButtons(false)], fetchReply: true });
    const collector = response.createMessageComponentCollector({ componentType: ComponentType.Button, time: 60 * 1000 });
    collector.on('collect', async (btn) => {
      if (btn.user.id !== interaction.user.id) { await btn.reply({ flags: 64, content: '❌ This is not your game!' }); return; }
      const guess   = btn.customId === 'hol_higher' ? 'higher' : 'lower';
      const next    = randomNumber();
      const correct = (guess === 'higher' && next >= current) || (guess === 'lower' && next <= current);
      if (correct) { score++; current = next; addPoints(interaction.user.id, POINTS_PER_CORRECT); await btn.update({ embeds: [buildEmbed('correct', next)], components: [buildButtons(false)] }); }
      else { playing = false; incrementStat(interaction.user.id, 'hol_total_games'); updateIfHigher(interaction.user.id, 'hol_best_streak', score); await btn.update({ embeds: [buildEmbed('wrong', next)], components: [buildButtons(true)] }); collector.stop(); }
    });
    collector.on('end', async (_, reason) => {
      if (reason === 'time' && playing) { incrementStat(interaction.user.id, 'hol_total_games'); updateIfHigher(interaction.user.id, 'hol_best_streak', score); await interaction.editReply({ content: `⏰ Time is up! Final score: **${score}**`, components: [] }); }
    });
  },
};
HOLTS

# ---- src/commands/fun/hangman.ts ----
cat > src/commands/fun/hangman.ts << 'HANGMANTS'
import { ChatInputCommandInteraction, SlashCommandBuilder, ActionRowBuilder, ButtonBuilder, ButtonStyle, ComponentType, EmbedBuilder } from 'discord.js';
import fetch from 'node-fetch';
import { ensureUser, incrementStat, addPoints } from '../../database/db';

const FALLBACK_WORDS = ['javascript','typescript','discord','hangman','programming','elephant','giraffe','penguin','dolphin','cheetah','mountain','volcano','glacier','canyon','desert','guitar','trumpet','violin','piano','castle'];

async function fetchRandomWord(): Promise<string> {
  try {
    const wordRes = await fetch('https://random-word-api.herokuapp.com/word?number=1');
    if (!wordRes.ok) throw new Error('fail');
    const wordData = await wordRes.json() as string[];
    const word = wordData[0].toLowerCase();
    if (!/^[a-pr-z]{4,10}$/.test(word)) throw new Error('invalid');
    const dictRes = await fetch(`https://api.dictionaryapi.dev/api/v2/entries/en/${word}`);
    if (!dictRes.ok) throw new Error('not found');
    return word;
  } catch { return FALLBACK_WORDS[Math.floor(Math.random() * FALLBACK_WORDS.length)]; }
}

async function fetchDefinition(word: string): Promise<string> {
  try {
    const res  = await fetch(`https://api.dictionaryapi.dev/api/v2/entries/en/${word}`);
    if (!res.ok) return '';
    const data = await res.json() as any[];
    return data?.[0]?.meanings?.[0]?.definitions?.[0]?.definition ?? '';
  } catch { return ''; }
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

const BUTTON_ROWS = [['a','b','c','d','e'],['f','g','h','i','j'],['k','l','m','n','o'],['p','r','s','t','u'],['v','w','x','y','z']];
const WIN_POINTS = 50;

function buildEmbed(word: string, guessed: Set<string>, wrong: string[], status: 'playing'|'won'|'lost', definition: string): EmbedBuilder {
  const display      = word.split('').map((l) => (guessed.has(l) ? `**${l.toUpperCase()}**` : '\\_')).join(' ');
  const wrongDisplay = wrong.length > 0 ? wrong.join(', ').toUpperCase() : 'None';
  let color: number; let title: string;
  if      (status === 'won')  { color = 0x57f287; title = `🎉 You won! (+${WIN_POINTS} points)`; }
  else if (status === 'lost') { color = 0xed4245; title = '💀 Game over!'; }
  else                        { color = 0x5865f2; title = '🎮 Hangman'; }
  const embed = new EmbedBuilder().setTitle(title).setColor(color)
    .addFields({ name: 'Word', value: display }, { name: 'Wrong Guesses', value: `${wrongDisplay} (${wrong.length}/6)` }, { name: 'Gallows', value: STAGES[wrong.length] });
  if (status === 'won' || status === 'lost') {
    embed.addFields({ name: 'The word was', value: word.toUpperCase() });
    if (definition) embed.addFields({ name: 'Definition', value: definition });
  }
  return embed;
}

function buildButtons(guessed: Set<string>, disabled: boolean): ActionRowBuilder<ButtonBuilder>[] {
  return BUTTON_ROWS.map((chunk) => new ActionRowBuilder<ButtonBuilder>().addComponents(
    chunk.map((letter) => new ButtonBuilder().setCustomId(`hangman_${letter}`).setLabel(letter.toUpperCase()).setStyle(ButtonStyle.Secondary).setDisabled(disabled || guessed.has(letter)))
  ));
}

module.exports = {
  data: new SlashCommandBuilder().setName('hangman').setDescription('Play a game of Hangman with a random dictionary word!'),
  async execute(interaction: ChatInputCommandInteraction) {
    await interaction.deferReply();
    ensureUser(interaction.user.id, interaction.user.username);
    const word = await fetchRandomWord(); const definition = await fetchDefinition(word);
    const guessed = new Set<string>(); const wrong: string[] = [];
    const response = await interaction.editReply({ embeds: [buildEmbed(word, guessed, wrong, 'playing', definition)], components: buildButtons(guessed, false) });
    const collector = response.createMessageComponentCollector({ componentType: ComponentType.Button, time: 5 * 60 * 1000 });
    collector.on('collect', async (btn) => {
      if (btn.user.id !== interaction.user.id) { await btn.reply({ flags: 64, content: '❌ This is not your game!' }); return; }
      const letter = btn.customId.replace('hangman_', '');
      guessed.add(letter); if (!word.includes(letter)) wrong.push(letter);
      const won = word.split('').every((l) => guessed.has(l)); const lost = wrong.length >= 6;
      const status = won ? 'won' : lost ? 'lost' : 'playing';
      if (won) { incrementStat(interaction.user.id, 'hangman_wins'); addPoints(interaction.user.id, WIN_POINTS); }
      else if (lost) { incrementStat(interaction.user.id, 'hangman_losses'); }
      await btn.update({ embeds: [buildEmbed(word, guessed, wrong, status, definition)], components: buildButtons(guessed, won || lost) });
      if (won || lost) collector.stop();
    });
    collector.on('end', async (_, reason) => {
      if (reason === 'time') {
        incrementStat(interaction.user.id, 'hangman_losses');
        const e = buildEmbed(word, guessed, wrong, 'lost', definition).setTitle('⏰ Time is up!').addFields({ name: 'The word was', value: word.toUpperCase() });
        await interaction.editReply({ embeds: [e], components: buildButtons(guessed, true) });
      }
    });
  },
};
HANGMANTS

# ---- src/commands/fun/trivia.ts ----
cat > src/commands/fun/trivia.ts << 'TRIVATS'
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

interface TriviaResult { category: string; type: string; difficulty: string; question: string; correct_answer: string; incorrect_answers: string[]; }
interface TriviaResponse { response_code: number; results: TriviaResult[]; }

let sessionToken: string | null = null;

async function fetchSessionToken(): Promise<string | null> {
  try { const res = await fetch('https://opentdb.com/api_token.php?command=request'); if (!res.ok) return null; const data = await res.json() as any; if (data.response_code !== 0) return null; console.log('✅ OpenTDB session token acquired'); return data.token; } catch { return null; }
}
async function resetSessionToken(token: string): Promise<string | null> {
  try { const res = await fetch(`https://opentdb.com/api_token.php?command=reset&token=${token}`); if (!res.ok) return null; const data = await res.json() as any; if (data.response_code !== 0) return null; console.log('🔄 OpenTDB session token reset'); return data.token; } catch { return null; }
}
async function getToken(): Promise<string | null> { if (!sessionToken) sessionToken = await fetchSessionToken(); return sessionToken; }
async function fetchTrivia(category: string, difficulty: string): Promise<TriviaResult | null> {
  try {
    const token = await getToken();
    let url = 'https://opentdb.com/api.php?amount=1&type=multiple';
    if (category !== '0') url += `&category=${category}`; if (difficulty !== 'any') url += `&difficulty=${difficulty}`; if (token) url += `&token=${token}`;
    const res = await fetch(url); if (!res.ok) return null; const data = await res.json() as TriviaResponse;
    if (data.response_code === 3) { sessionToken = await fetchSessionToken(); return fetchTrivia(category, difficulty); }
    if (data.response_code === 4) { if (sessionToken) sessionToken = await resetSessionToken(sessionToken); return fetchTrivia(category, difficulty); }
    if (data.response_code !== 0 || data.results.length === 0) return null;
    return data.results[0];
  } catch { return null; }
}
function shuffle<T>(arr: T[]): T[] { const a = [...arr]; for (let i = a.length - 1; i > 0; i--) { const j = Math.floor(Math.random() * (i + 1)); [a[i], a[j]] = [a[j], a[i]]; } return a; }
function difficultyColor(d: string): number { return d === 'easy' ? 0x57f287 : d === 'medium' ? 0xfee75c : d === 'hard' ? 0xed4245 : 0x5865f2; }
function difficultyEmoji(d: string): string { return d === 'easy' ? '🟢' : d === 'medium' ? '🟡' : d === 'hard' ? '🔴' : '⚪'; }
function pointsForDifficulty(d: string): number { return d === 'easy' ? 10 : d === 'medium' ? 20 : d === 'hard' ? 40 : 10; }

module.exports = {
  data: new SlashCommandBuilder().setName('trivia').setDescription('Answer a trivia question!')
    .addStringOption((o) => o.setName('category').setDescription('Choose a category (default: random)').setRequired(false).addChoices(...CATEGORIES))
    .addStringOption((o) => o.setName('difficulty').setDescription('Choose a difficulty (default: any)').setRequired(false).addChoices({ name: '🟢 Easy', value: 'easy' }, { name: '🟡 Medium', value: 'medium' }, { name: '🔴 Hard', value: 'hard' })),
  async execute(interaction: ChatInputCommandInteraction) {
    await interaction.deferReply();
    ensureUser(interaction.user.id, interaction.user.username);
    const category = interaction.options.getString('category') ?? '0'; const difficulty = interaction.options.getString('difficulty') ?? 'any';
    const result = await fetchTrivia(category, difficulty);
    if (!result) { await interaction.editReply('❌ Could not fetch a trivia question. Please try again!'); return; }
    const question = he.decode(result.question); const correctAnswer = he.decode(result.correct_answer);
    const allAnswers = shuffle([correctAnswer, ...result.incorrect_answers.map((a) => he.decode(a))]);
    const diffEmoji = difficultyEmoji(result.difficulty); const color = difficultyColor(result.difficulty); const pts = pointsForDifficulty(result.difficulty);
    const response = await interaction.editReply({
      embeds: [new EmbedBuilder().setTitle('🧠 Trivia Time!').setColor(color).addFields({ name: 'Category', value: he.decode(result.category) }, { name: 'Difficulty', value: `${diffEmoji} ${result.difficulty.charAt(0).toUpperCase() + result.difficulty.slice(1)}` }, { name: 'Question', value: question }).setFooter({ text: `You have 30 seconds to answer! Correct = +${pts} points` })],
      components: [new ActionRowBuilder<ButtonBuilder>().addComponents(allAnswers.map((answer, index) => new ButtonBuilder().setCustomId(`trivia_${index}`).setLabel(answer).setStyle(ButtonStyle.Primary)))],
    });
    const collector = response.createMessageComponentCollector({ componentType: ComponentType.Button, time: 30 * 1000, max: 1 });
    collector.on('collect', async (btn) => {
      if (btn.user.id !== interaction.user.id) { await btn.reply({ flags: 64, content: '❌ This is not your question!' }); return; }
      const selectedAnswer = allAnswers[parseInt(btn.customId.replace('trivia_', ''))]; const isCorrect = selectedAnswer === correctAnswer;
      if (isCorrect) { incrementStat(interaction.user.id, 'trivia_correct'); addPoints(interaction.user.id, pts); } else { incrementStat(interaction.user.id, 'trivia_incorrect'); }
      await btn.update({
        embeds: [new EmbedBuilder().setTitle(isCorrect ? `✅ Correct! (+${pts} points)` : '❌ Wrong!').setColor(isCorrect ? 0x57f287 : 0xed4245).addFields({ name: 'Category', value: he.decode(result.category) }, { name: 'Difficulty', value: `${diffEmoji} ${result.difficulty.charAt(0).toUpperCase() + result.difficulty.slice(1)}` }, { name: 'Question', value: question }, { name: 'Your Answer', value: selectedAnswer }, { name: 'Correct Answer', value: correctAnswer })],
        components: [new ActionRowBuilder<ButtonBuilder>().addComponents(allAnswers.map((answer, index) => new ButtonBuilder().setCustomId(`trivia_result_${index}`).setLabel(answer).setStyle(answer === correctAnswer ? ButtonStyle.Success : answer === selectedAnswer ? ButtonStyle.Danger : ButtonStyle.Secondary).setDisabled(true)))],
      });
      collector.stop();
    });
    collector.on('end', async (collected, reason) => {
      if (reason === 'time' && collected.size === 0) {
        incrementStat(interaction.user.id, 'trivia_incorrect');
        await interaction.editReply({
          embeds: [new EmbedBuilder().setTitle('⏰ Time is up!').setColor(0xed4245).addFields({ name: 'Category', value: he.decode(result.category) }, { name: 'Difficulty', value: `${diffEmoji} ${result.difficulty.charAt(0).toUpperCase() + result.difficulty.slice(1)}` }, { name: 'Question', value: question }, { name: 'Correct Answer', value: correctAnswer })],
          components: [new ActionRowBuilder<ButtonBuilder>().addComponents(allAnswers.map((answer, index) => new ButtonBuilder().setCustomId(`trivia_timeout_${index}`).setLabel(answer).setStyle(answer === correctAnswer ? ButtonStyle.Success : ButtonStyle.Secondary).setDisabled(true)))],
        });
      }
    });
  },
};
TRIVATS

# ---- src/commands/fun/blackjack.ts ----
cat > src/commands/fun/blackjack.ts << 'BLACKJACKTS'
import { ChatInputCommandInteraction, SlashCommandBuilder, ActionRowBuilder, ButtonBuilder, ButtonStyle, ComponentType, EmbedBuilder } from 'discord.js';
import { ensureUser, incrementStat, addPoints } from '../../database/db';

type Card = { suit: string; value: string };
const SUITS = ['♠️','♥️','♦️','♣️']; const VALUES = ['A','2','3','4','5','6','7','8','9','10','J','Q','K'];
const WIN_POINTS = 50; const BLACKJACK_POINTS = 75; const TIE_POINTS = 10;

function buildDeck(): Card[] { const deck: Card[] = []; for (const suit of SUITS) for (const value of VALUES) deck.push({ suit, value }); return deck; }
function shuffleDeck(deck: Card[]): Card[] { const d = [...deck]; for (let i = d.length - 1; i > 0; i--) { const j = Math.floor(Math.random() * (i + 1)); [d[i], d[j]] = [d[j], d[i]]; } return d; }
function cardValue(card: Card): number { if (['J','Q','K'].includes(card.value)) return 10; if (card.value === 'A') return 11; return parseInt(card.value); }
function handTotal(hand: Card[]): number { let total = hand.reduce((sum, card) => sum + cardValue(card), 0); let aces = hand.filter((c) => c.value === 'A').length; while (total > 21 && aces > 0) { total -= 10; aces--; } return total; }
function formatHand(hand: Card[], hideSecond = false): string { return hand.map((card, i) => (hideSecond && i === 1 ? '🂠' : `${card.value}${card.suit}`)).join('  '); }
function buildEmbed(playerHand: Card[], dealerHand: Card[], status: 'playing'|'win'|'lose'|'tie'|'blackjack'|'bust', hideDealer = true): EmbedBuilder {
  const playerTotal = handTotal(playerHand); const dealerTotal = handTotal(dealerHand);
  let title: string; let color: number;
  if      (status === 'playing')   { title = '🃏 Blackjack';                               color = 0x5865f2; }
  else if (status === 'blackjack') { title = `🎉 Blackjack! (+${BLACKJACK_POINTS} points)`; color = 0xffd700; }
  else if (status === 'win')       { title = `✅ You win! (+${WIN_POINTS} points)`;          color = 0x57f287; }
  else if (status === 'bust')      { title = '💥 Bust! You lose!';                          color = 0xed4245; }
  else if (status === 'lose')      { title = '❌ You lose!';                                color = 0xed4245; }
  else                             { title = `🤝 It's a tie! (+${TIE_POINTS} points)`;      color = 0xfee75c; }
  return new EmbedBuilder().setTitle(title).setColor(color).addFields({ name: `Dealer's Hand ${hideDealer ? '' : `(${dealerTotal})`}`, value: formatHand(dealerHand, hideDealer) }, { name: `Your Hand (${playerTotal})`, value: formatHand(playerHand) });
}
function buildButtons(disabled: boolean): ActionRowBuilder<ButtonBuilder> {
  return new ActionRowBuilder<ButtonBuilder>().addComponents(
    new ButtonBuilder().setCustomId('bj_hit').setLabel('👆 Hit').setStyle(ButtonStyle.Success).setDisabled(disabled),
    new ButtonBuilder().setCustomId('bj_stand').setLabel('✋ Stand').setStyle(ButtonStyle.Danger).setDisabled(disabled)
  );
}

module.exports = {
  data: new SlashCommandBuilder().setName('blackjack').setDescription('Play a game of Blackjack against the dealer!'),
  async execute(interaction: ChatInputCommandInteraction) {
    ensureUser(interaction.user.id, interaction.user.username);
    let deck = shuffleDeck(buildDeck()); const player: Card[] = [deck.pop()!, deck.pop()!]; const dealer: Card[] = [deck.pop()!, deck.pop()!];
    if (handTotal(player) === 21) { incrementStat(interaction.user.id, 'blackjack_wins'); addPoints(interaction.user.id, BLACKJACK_POINTS); await interaction.reply({ embeds: [buildEmbed(player, dealer, 'blackjack', false)], components: [buildButtons(true)] }); return; }
    const response = await interaction.reply({ embeds: [buildEmbed(player, dealer, 'playing', true)], components: [buildButtons(false)], fetchReply: true });
    const collector = response.createMessageComponentCollector({ componentType: ComponentType.Button, time: 60 * 1000 });
    collector.on('collect', async (btn) => {
      if (btn.user.id !== interaction.user.id) { await btn.reply({ flags: 64, content: '❌ This is not your game!' }); return; }
      if (btn.customId === 'bj_hit') {
        player.push(deck.pop()!); const total = handTotal(player);
        if (total > 21) { incrementStat(interaction.user.id, 'blackjack_losses'); await btn.update({ embeds: [buildEmbed(player, dealer, 'bust', false)], components: [buildButtons(true)] }); collector.stop(); return; }
        if (total === 21) { btn.customId = 'bj_stand'; } else { await btn.update({ embeds: [buildEmbed(player, dealer, 'playing', true)], components: [buildButtons(false)] }); return; }
      }
      if (btn.customId === 'bj_stand') {
        while (handTotal(dealer) < 17) dealer.push(deck.pop()!);
        const playerTotal = handTotal(player); const dealerTotal = handTotal(dealer);
        let status: 'win'|'lose'|'tie';
        if (dealerTotal > 21 || playerTotal > dealerTotal) status = 'win'; else if (playerTotal < dealerTotal) status = 'lose'; else status = 'tie';
        if (status === 'win') { incrementStat(interaction.user.id, 'blackjack_wins'); addPoints(interaction.user.id, WIN_POINTS); }
        else if (status === 'lose') { incrementStat(interaction.user.id, 'blackjack_losses'); }
        else { incrementStat(interaction.user.id, 'blackjack_ties'); addPoints(interaction.user.id, TIE_POINTS); }
        await btn.update({ embeds: [buildEmbed(player, dealer, status, false)], components: [buildButtons(true)] }); collector.stop();
      }
    });
    collector.on('end', async (_, reason) => { if (reason === 'time') await interaction.editReply({ content: '⏰ Time is up! Game over.', components: [] }); });
  },
};
BLACKJACKTS

# ---- Build & Deploy ----
echo ""
echo ">> Building TypeScript..."
npm run build

echo ""
echo ">> Registering slash commands globally..."
npx ts-node src/deploy-commands.ts

echo ""
echo ">> Starting bot with PM2..."
pm2 start dist/index.js --name discord-bot
pm2 save
pm2 startup

echo ""
echo "======================================"
echo "✅ EmpireBot is up and running!"
echo "   Use 'pm2 logs discord-bot' to view logs"
echo "   Use 'pm2 status' to check status"
echo "   Remember: global commands take up to 1 hour to appear"
echo "======================================"
