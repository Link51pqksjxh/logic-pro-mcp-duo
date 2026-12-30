# Logic Pro 12.3 · 自动化与 MIDI CC

## 当前工程与离线副本

要在打开的工程里调整自动化点或 CC，请先看[实时编辑步骤](Live.md)。下文的批量写入示例使用独立副本。

| 用途 | MCP 入口 | 生效位置 |
|---|---|---|
| 在当前工程里写入 | logic_project 的 automation_set_live、cc_set_live | 写入当前工程的可见自动化点或指定 CC 事件，保留未保存状态。 |
| 直接调音量推子 | logic_mixer 的 set_volume | 即时操作当前 Logic 工程。Read 模式下，现有曲线可能在播放或移动播放头后重新接管。 |
| 读取未保存的 MIDI 事件 | logic_midi 的 read_selected_region_events | 选中一个片段，在列表编辑器的“事件”中进入片段内部。controllers 和 cc_count 返回实际显示并能解析的控制器，长列表和筛选可能影响完整性。 |
| 查看音量、插件和 MIDI 事件 | logic_project 的 offline_read | 上次保存的 .logicx。project.automation 记录轨道曲线，project.regions 的 events 区分音符和 controller。 |
| 写入音量、声像、插件参数、MIDI CC | logic_project 的 offline_edit，指定 mode 为 automation_copy | 在原文件旁创建新 .logicx。源工程可以开着，不会写到当前窗口，也不包含尚未保存的修改。 |

轨道音量用 dB。CC7 是发送给音源的 MIDI 音量，CC11 是表情，CC1 是调制。它们如何影响听感取决于音源映射。仅移动轨道推子不会生成 MIDI CC。

## 可以直接对助手说

- 把选中的轨道推子调到 −6 dB，读回结果，不写曲线。
- 根据上次保存的工程创建副本，从第 17 到 21 小节把主唱音量从 −9 dB 渐变至 −6 dB，保留其他轨道。
- 读取弦乐片段现有的 CC1 与 CC11，在新副本里把第一个四分音符的 CC11 从 45 渐变到 95。

## 调用示例

下面的示例仅适用于同时存在 Audio 1 通道和 AutoCheck 片段的测试工程。实际操作先用 offline_read 取通道标识及片段编号。片段可用唯一名称或 #N。自动化 bar 从第 1 小节开始。CC 使用裁切后片段内相对 tick，从 0 开始，每四分音符 960 tick。轨道自动化的绝对 tick 坐标与 CC 不同，建议轨道使用 bar。

```json
{
  "command": "offline_edit",
  "params": {
    "mode": "automation_copy",
    "source": "/Users/example/Music/Example.logicx",
    "destination": "/Users/example/Music/Example-Automation.logicx",
    "confirmed": true,
    "edits": [
      {"field":"automation_fade","channel":"Audio 1","parameter":"volume","from_bar":3,"to_bar":4,"from_value":-10,"to_value":-20},
      {"field":"cc_fade","region":"AutoCheck","midi_channel":1,"cc":11,"from_tick":120,"to_tick":1080,"from_value":44,"to_value":112,"step_ticks":240}
    ]
  }
}
```

- 轨道可用 automation_set、automation_add、automation_change、automation_delete、automation_clear、automation_fade、automation_trim。插件需指定已占用的 slot 和可识别的参数名，例如 Channel EQ 的 Peak 1 Gain。未验证所有插件，无法识别的名称会被拒绝。
- MIDI 可用 cc_set、cc_add、cc_change、cc_delete、cc_clear、cc_fade。控制器编号为 0–119，数值为 0–127，MIDI 通道为 1–16。别名、循环片段、带调号事件或格式不明的片段会拒绝写入。裁切片段保留可见范围之外的事件。
- set 会替换目标曲线，clear 不指定范围时会清空目标曲线。局部修改优先使用 add、change 或指定范围。CC 渐变由多条控制器事件构成，Logic 再次存储时可能补入中间点。
- 新模式限 12.3.x 与文件格式 2513，要求单一项目备选、绝对路径、同目录全新目标。不复制未存储操作，副本移除原工程的临时恢复和撤销记录。外部音频仍依赖原有媒体路径。
- disk_readback=true 表示已核对写入后的文件。verified=false、logic_resave_verified=false 表示程序没有替你打开或存储生成的副本。正式使用前请在 Logic 中复核目标曲线。


## MIDI 导入与音符读取


以下均为 logic_midi 工具的参数。把路径替换为实际绝对路径。

**自动导入**　让目标工程处于前台，暂停播放与录音，将文件选择器设成列表视图，边栏保留个人主目录。中文路径直接操作 Logic 文件面板的控件，无需模拟键盘按键。除原有缓存外，还会在主目录创建仅当前用户可读写的随机临时 MIDI，调用结束时清理。程序确认选中的是预期文件地址后才按“导入”。可能改变文件选择器上次所在目录。

```json
{"command":"import_file","params":{"path":"/Users/example/Music/example.mid"}}
```

等到 verified=true 再执行下一次导入。若超时或返回未验证，先看实际新增轨道和片段，避免重复导入。其他依赖模拟按键的命令仍可能被 Bob 等悬浮窗口阻挡。

**读当前片段**　选中一个名称唯一的 MIDI 片段，打开“列表编辑器 → 事件”，确认事件未被隐藏。读到的是界面显示的小节、拍、细分及刻度。若完整选择范围无法证明，结果会标明局部观察。不要将其作为完整工程清单或写入依据。

```json
{"command":"read_selected_region_events","params":{}}
```

检查 notes、note_count 和 undecoded_or_non_note_rows。canonical_notes_complete=false 表示无法保证已取得所有音符，尤其是长列表、隐藏行或有筛选时。

**读上次保存的版本**　不需要先保存当前改动。region_tick 以片段起点为零，时值按每四分音符 960 刻度计算。可传 slot 指定片段。若返回 next_offset，将它作为下次 offset，直到没有 next_offset。

```json
{"command":"read_saved_notes","params":{"path":"/Users/example/Music/example.logicx","offset":0,"limit":512}}
```
