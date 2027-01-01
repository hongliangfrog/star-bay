# Star Bay (星湾镇)

> [中文说明](README.md) · **Download**: [Releases (v1.2.0 Linux)](https://github.com/hongliangfrog/star-bay/releases/tag/v1.2.0) · **License**: [MIT](LICENSE)

![Star Bay Relationships](docs/assets/starbay-people.png)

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
