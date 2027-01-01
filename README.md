<div align="center">

# Star Bay (星湾镇)

**A single-player AI resident social life simulation game**  
Residents remember what you said · Rumors spread · Daily 6:00 AM newspaper · Cloud / Local Ollama / Rule-based auto-fallback

<p>
  <a href="https://github.com/hongliangfrog/star-bay/releases/tag/v1.2.0"><img src="https://img.shields.io/badge/Release-v1.2.0%20Linux-2563eb?style=flat-square&logo=linux&logoColor=white" alt="Release v1.2.0" /></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-10b981?style=flat-square" alt="License MIT" /></a>
  <img src="https://img.shields.io/badge/Engine-Godot%204.7-478CBF?style=flat-square&logo=godotengine&logoColor=white" alt="Godot 4.7" />
  <img src="https://img.shields.io/badge/Server-Python-3776AB?style=flat-square&logo=python&logoColor=white" alt="Python" />
  <img src="https://img.shields.io/badge/AI-Ollama%20%7C%20OpenAI%20%7C%20Rules-0f172a?style=flat-square" alt="AI Support" />
</p>

<p>
  <a href="README.zh-CN.md">中文说明</a> ·
  <a href="https://github.com/hongliangfrog/star-bay/releases/tag/v1.2.0">Download Linux Build</a> ·
  <a href="#features-v120-social-edition">Features</a> ·
  <a href="#3-tier-ai-model-support-auto-fallback">AI Tiers</a>
</p>

<table align="center">
  <tr>
    <td align="center"><img src="docs/assets/starbay-day.png" width="420" alt="Star Bay Sunny Daytime Town" /></td>
    <td align="center"><img src="docs/assets/starbay-sunset.png" width="420" alt="Star Bay Golden Sunset Skyline" /></td>
  </tr>
  <tr>
    <td align="center"><sub><b>Daytime Town &amp; Story</b><br/>Sunny central plaza with interactive NPC dialogue</sub></td>
    <td align="center"><sub><b>Dusk &amp; City Lights</b><br/>Star Bay bridge, mountains &amp; warm town lights</sub></td>
  </tr>
  <tr>
    <td align="center"><img src="docs/assets/starbay-people.png" width="420" alt="Star Bay AI Agent Relationships & Memory" /></td>
    <td align="center"><img src="docs/assets/starbay-paper.png" width="420" alt="Star Bay AI Society Morning Paper" /></td>
  </tr>
  <tr>
    <td align="center"><sub><b>AI Agents &amp; Relationships</b><br/>Memories, worries, affinity &amp; deep chat</sub></td>
    <td align="center"><sub><b>AI Society &amp; Morning Paper</b><br/>Daily 6:00 AM summary of real events &amp; rumors</sub></td>
  </tr>
</table>

</div>

---

A single-player **AI resident social life simulation game** built with **Godot 4.7 + Python**. Move into the seaside town left by your grandfather — residents remember what you said, keep or remember broken promises, spread rumors, and send you a morning newspaper every day at 6:00 AM.

## Features (v1.2.0 Social Edition)

- **Main Story**: *Grandpa's Study* — prologue + 3 chapters + finale with a hidden "Star Core" mystery hook.
- **Star Bay Morning Paper**: daily newspaper at 6:00 AM summarizing real events, kept/broken promises, friendships, and town rumors.
- **Relationships, Invites & Secrets**: affinity cards, daily NPC invites (coffee, chess…), 2 unlockable secrets per core resident, and multi-turn deep chats.
- **Words Are Actions**: resolve residents' worries, watch your words propagate to third parties, and trigger memory callbacks.
- **Life Sim**: wallet, part-time jobs, home decorating, owning a shop, cafés, public transit, cycling, stargazing, piano, and festivals.
- **Parkable Adventure Mode**: set `features.adventure: true` in `content/world.yaml` to re-enable the 2056 adventure & defense lines.

## 3-Tier AI Model Support (Auto-Fallback)

| Tier | Setup | Notes |
| --- | --- | --- |
| **A. Cloud** | Copy `server/server.env.example` → `server/.env` | Any OpenAI/Anthropic-compatible API |
| **B. Local** | Install Ollama & `ollama pull qwen3.5:2b` | Auto-detected when Tier A is unset (~33 tok/s on GTX 1060) |
| **C. Rule-based** | Zero setup | Templates + full memory, invites, and newspaper loop |

## Quick Start

Download the prebuilt Linux package from [Releases](https://github.com/hongliangfrog/star-bay/releases), or run from source:

```bash
./start.sh
```

> **Note**: Performance optimization (frame-time stutters) is still in progress. Issues and PRs are welcome!

## License

[MIT](LICENSE)
