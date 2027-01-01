# 数字小镇 · 客户端 ⇄ 服务器协议 v1

传输：本机 WebSocket `ws://127.0.0.1:8765`，文本帧，每帧一个 JSON 对象，字段 `type` 区分消息。
坐标：2D 平面 `(x, z)`，单位米；客户端映射为 Godot `Vector3(x, 0, z)`。
时间：游戏分钟 `t`（float），`t=0` 为第 1 天 00:00（周一）。
请求/响应：客户端可带整数 `req`，服务器对该请求的响应会原样带回 `req`。
口令：服务器设置了 `TOWN_TOKEN` 时，`god` / `player_say` / `save` / `load` 需带 `token` 字段。

## 服务器 → 客户端

| type | 频率 | 字段 |
|---|---|---|
| `hello` | 连接时 / 读档后 | `map{name,size,roads,zones,buildings[],plots[]}`、`agents[]`（公共状态 + `appearance` + `gender`）、`time`、`weather`、`events[]`、`posts[]`、`news[]`、`chronicle`、`gov`、`stats`、`llm`、`catalog[]`（可触发的随机事件）、`auth_required`、`director` |
| `tick` | 5 Hz | `time`、`weather`、`agents[]`（仅变化的居民公共状态） |
| `batch` | 5 Hz（有内容时） | `messages[]`：下列异步消息的集合 |
| `event` | 异步 | `event{id,t,time,type,text,actors[],importance,place,data}` |
| `dialogue_start` / `dialogue_end` | 异步 | `id,a,b,a_name,b_name,place,place_name,t` |
| `dialogue_line` | 异步 | `conv,speaker,listener,name,to_name,text,emotion,intent,t,time` |
| `post` / `post_update` | 异步 | `post{id,author,author_name,text,t,time,likes,comments[],kind}` |
| `news` / `news_update` | 异步 | `news{id,t,time,title,body,author_name}` |
| `chronicle` / `chronicle_update` | 每日 | `item{day,title,body,headlines[],stats}` |
| `stats` | 每日 | `stats{day,population,gdp,unemployment,gini,happiness,treasury,...}` |
| `building` | 异步 | `building{...}`：新建 / 状态变化（`status`: open / construction / closed） |
| `agent_added` / `agent_removed` | 异步 | `agent{...}, appearance` / `id` |
| `weather` / `time` | 异步 | 同名字段 |
| 响应类 | 按需 | `agent_detail`、`stats_view`、`graph`、`gov_view`、`chronicle_view`、`feed`、`orgs`、`god_result`、`saved`、`saves`、`pong`、`error` |

### 居民公共状态（`agents[]` 元素）

```json
{"id":"chen_mo","name":"陈默","pos":[12.5,-86.4],"heading":1.57,"place":null,
 "path":[[x,z],...],"path_t0":1234.5,"speed":5.0,"visible":true,
 "action":"travel","label":"前往晴空咖啡馆","anim":"walk","emotion":"愉快","valence":0.31,
 "bubble":{"text":"…","kind":"say|think|sleep","until":1240.0,"emotion":"开心"},
 "thought":"…","convo":"c12","job":"程序员","stage":"adult","age":28,"alive":true,
 "money":1500,"happiness":72,"rev":57}
```

行走中 `path` 非空：客户端按 `pos(t) = 沿 path 走 (t - path_t0) × speed 米` 自行插值，无需高频位置同步。

## 客户端 → 服务器

| type | 字段 | 说明 |
|---|---|---|
| `ping` | | |
| `set_speed` | `speed`（0.1~120，游戏分钟/真实秒） | 同时取消暂停 |
| `pause` | `paused`（可省略=切换） | |
| `select_agent` | `id` | |
| `get_agent_detail` | `id` | → `agent_detail` |
| `get_stats` / `get_graph` / `get_gov` / `get_chronicle` / `get_feed` / `get_orgs` | | 面板数据 |
| `player_say` | `id, text, name` | 居民模式：对居民说话，回复以 `dialogue_line` 推送 |
| `god` | `action` + 参数 | 见下 |
| `save` | `name`（可省略=当前存档） | |
| `list_saves` | | |
| `load` | `name` | 成功后服务器重新发送 `hello` |

### 上帝模式 `god.action`

`trigger_event{id}`、`random_event`、`add_agent{name?,occupation?}`、`remove_agent{id}`、`set_policy{key,value}`、
`set_weather{kind,hours}`、`give_money{id,amount}`、`oracle{id,text,as_goal}`、`director{enabled}`、
`startup{id,blueprint}`、`festival{name,place}`。
