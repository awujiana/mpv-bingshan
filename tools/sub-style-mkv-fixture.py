#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""v1.0.9 真机 E2E 夹具：用纯 Python 生成「内封 ASS 字幕」的最小 Matroska。

为什么需要自己写 muxer
----------------------
`uosc_subtitle_style` v1.0.9 的 ASS `Fontsize` 通道只在
`current-tracks/sub.external == false`（**内封**轨）时启用，因为只有内封 ASS
才会同时具备「带 `\\pos` 的 explicit 事件」+ 可读的 `sub-ass-extradata`。
用 `--sub-file=x.ass` 加载的是外挂轨，测不到新通道；直接 `mpv x.ass`
又因为没有视频/音频流而拒绝加载；真实示例 MKV 有 4.1 GB 且不在仓库里，
不可能进门禁。本机也没有 ffmpeg。

所以这里直接按 EBML/Matroska 规范写一个最小容器（约 5 KB）：

* 1 条 `V_MJPEG` 视频轨 —— Pillow 生成的 640x360 单帧静态画面，
  `bars>0` 时上下各留 `bars` px 纯黑条（模拟视频内嵌黑边，不是窗口 letterbox）。
* 1 条 `S_TEXT/ASS` 字幕轨 —— `CodecPrivate` 存 ASS 头（含 `PlayResY` 与
  `Style: Default,...,Fontsize`），`BlockGroup` 存事件；mpv 解析后
  `track-list` 里该轨 `external=false`，`sub-ass-extradata` 可读。

事件固定两条：`{\\pos(320,60)}TOPDIALOG`（explicit，`sub-pos`/`sub-scale`/
`sub-font-size` 对它无效，正是用户报障的「点缩放没反应」）与
`BOTTOMDIALOG`（普通对白，走原生通道）。探针只统计上字幕带 y20..130，
避开底部 OSD 提示与 uosc 控件。

用法
----
由 `tools/sub-style-e2e.py` 通过 importlib 调用 `build(path, bars=...)`；
也可单独运行生成文件自查：

    C:\\Python314\\python.exe tools/sub-style-mkv-fixture.py out.mkv 24
"""

import io
import struct

from PIL import Image

WIDTH, HEIGHT = 640, 360
DEFAULT_FONTSIZE = 20
DEFAULT_EVENTS = (
    '{\\pos(320,60)}TOPDIALOG',
    'BOTTOMDIALOG',
)

# ASS 样式表必须写在 CodecPrivate 里（Matroska 的 S_TEXT/ASS 规范）：
# 事件块只带 ReadOrder/Layer/Style/.../Text，样式表不会出现在 Block 内。
ASS_HEADER_TMPL = '''[Script Info]
ScriptType: v4.00+
PlayResX: {playres_x}
PlayResY: {playres_y}
WrapStyle: 0
ScaledBorderAndShadow: yes

[V4+ Styles]
Format: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, OutlineColour, BackColour, Bold, Italic, Underline, StrikeOut, ScaleX, ScaleY, Spacing, Angle, BorderStyle, Outline, Shadow, Alignment, MarginL, MarginR, MarginV, Encoding
Style: Default,Arial,{fontsize},{primary},&H000000FF,{outline_color},&H00000000,0,0,0,0,100,100,0,0,1,2,0,2,10,10,10,1

'''


# ---- 最小 EBML 编码 ----------------------------------------------------

def _size(n, width=None):
    """EBML VINT 尺寸（首位为标记位）。width 给定时按固定字节数编码。"""
    if width is None:
        for w in (1, 2, 3, 4, 8):
            if n < (1 << (7 * w)) - 1:
                width = w
                break
    if width is None:
        raise ValueError('payload too large')
    return (n | (1 << (7 * width))).to_bytes(width, 'big')


def _el(eid, payload, width=None):
    return bytes.fromhex(eid) + _size(len(payload), width) + payload


def _uint(v):
    return b'\x00' if v == 0 else v.to_bytes((v.bit_length() + 7) // 8, 'big')


def _u(eid, v):
    return _el(eid, _uint(v))


def _s(eid, v):
    return _el(eid, v.encode('utf-8') if isinstance(v, str) else v)


def _block_group(track_no, text, read_order=None, duration_ms=60000,
                 style='Default', timecode_ms=0, layer=0):
    """Matroska BlockGroup：Block + BlockDuration（TimecodeScale=1ms）。"""
    if read_order is None:
        payload = text                       # 视频帧：原始 JPEG 字节
    else:
        # S_TEXT/ASS 块格式：ReadOrder,Layer,Style,Actor,MarginL,MarginR,
        #                    MarginV,Effect,Text
        payload = ('%d,%d,%s,,0,0,0,,%s' % (read_order, layer, style, text)).encode('utf-8')
    block = (bytes([0x80 | track_no]) + struct.pack('>h', timecode_ms)
             + b'\x00' + payload)
    return _el('A0', _el('A1', block) + _u('9B', duration_ms))


def build(path, bars=0, fontsize=DEFAULT_FONTSIZE, events=DEFAULT_EVENTS,
          frame_color=(110, 110, 110), styles=(), extra_subs=(),
          lang=None, event_styles=None, event_layers=None, playres_y=None,
          primary_ass='&H00FFFFFF', outline_ass='&H00000000',
          video_frames=1, fps=25, event_times=None, event_durs=None,
          sec_event_times=None, sec_event_durs=None, width=None, height=None):
    """写出 MKV，返回 path。bars>0 表示上下各留这么多像素的纯黑条。

    v1.0.12 把夹具从「单内封 ASS 轨」拓展成可组合的多场景夹具：

    styles
        额外的 ASS ``Style:`` 行（不含换行），追加进第一条轨的 CodecPrivate。
        用来构造「Default=20 之外还有 Sign=60」的多样式表，验证字号基准
        只取最下面一行对白的 base_fontsize，不被大标题 / signs 样式拉偏。
    extra_subs
        额外的**内封** ASS 轨列表，每项形如::

            {'fontsize': int, 'playres_y': int,
             'events': tuple[str, ...], 'styles': tuple[str, ...],
             'lang': str}

        轨道号从 3 依次递增。各轨 PlayResY / Default.Fontsize 可故意不同，
        用来验证「切换内封轨后 Fontsize= / PlayResY= 绝对值必须重算」；
        ``lang`` 写进 Matroska TrackLanguage（如 ``chi`` / ``jpn``）用于双语识别。
    lang
        第一条字幕轨的 TrackLanguage（如 ``chi``）；不传则不写该元素。
    events
        事件文本可带 ASS ``\\N``，用于构造多行对白；也可带 ``{\\pos(...)}``
        构造 explicit 定位事件。所有既有调用不传新参数时行为完全不变。
    event_times / event_durs
        主轨事件的起始时间（ms）与持续时长（ms）列表；None 时维持旧行为
        （全部 t=0 起、60s 长）。用于构造「日文先出、中文延后」的真实
        粉字幕时序，复现首句中字丢失（v1.0.21 用户报障）。
    sec_event_times / sec_event_durs
        次轨（extra_subs 第 1 条）事件的起始 / 持续时间列表。
    width / height
        视频分辨率（默认 640x360）；1080p 夹具用于真实码率下的 demuxer 压力。
    """
    if not 0 <= bars < HEIGHT // 2:
        raise ValueError('bars out of range: %r' % (bars,))
    W = width or WIDTH
    H = height or HEIGHT
    if not 0 <= bars < H // 2:
        raise ValueError('bars out of range: %r' % (bars,))

    header = b''.join([
        _u('4286', 1),                 # EBMLVersion
        _u('42F7', 1),                 # EBMLReadVersion
        _u('42F2', 4),                 # EBMLMaxIDLength
        _u('42F3', 8),                 # EBMLMaxSizeLength
        _s('4282', 'matroska'),        # DocType
        _u('4287', 4),                 # DocTypeVersion
        _u('4285', 2),                 # DocTypeReadVersion
    ])
    ebml = _el('1A45DFA3', header)

    def make_header(pry, fs, extra_styles):
        head = ASS_HEADER_TMPL.format(playres_x=W, playres_y=pry, fontsize=fs,
                                      primary=primary_ass,
                                      outline_color=outline_ass)
        for line in extra_styles:
            head += line + '\n'
        return head

    ass_header = make_header(playres_y or HEIGHT, fontsize, styles)
    video_track = b''.join([
        _u('D7', 1),                   # TrackNumber
        _u('73C5', 2),                 # TrackUID
        _u('83', 1),                   # TrackType=video
        _s('86', 'V_MJPEG'),           # CodecID
        _u('9C', 0),                   # FlagLacing=0
        _el('E0', _u('B0', W) + _u('BA', H)),   # Video/PixelWidth/Height
    ])
    sub_track_parts = [
        _u('D7', 2),                   # TrackNumber
        _u('73C5', 3),                 # TrackUID
        _u('83', 17),                  # TrackType=subtitle
        _s('86', 'S_TEXT/ASS'),
        _s('63A2', ass_header),        # CodecPrivate = ASS 头
    ]
    if lang:
        sub_track_parts.append(_s('22B59C', lang))
    sub_track = b''.join(sub_track_parts)
    info = b''.join([
        _u('2AD7B1', 1000000),         # TimecodeScale = 1ms
        _s('4D80', 'sub-style-e2e'),
        _s('5741', 'sub-style-e2e'),
    ])
    sub_tracks = b''
    for i, spec in enumerate(extra_subs):
        extra_parts = [
            _u('D7', 3 + i),               # TrackNumber
            _u('73C5', 4 + i),             # TrackUID
            _u('83', 17),                  # TrackType=subtitle
            _s('86', 'S_TEXT/ASS'),
            _s('63A2', make_header(
                spec.get('playres_y', HEIGHT),
                spec.get('fontsize', DEFAULT_FONTSIZE),
                spec.get('styles') or ())),
        ]
        if spec.get('lang'):
            extra_parts.append(_s('22B59C', spec['lang']))
        sub_tracks += _el('AE', b''.join(extra_parts))
    tracks = _el('1654AE6B',
                 _el('AE', video_track) + _el('AE', sub_track) + sub_tracks)

    frame = Image.new('RGB', (W, H), (0, 0, 0))
    if bars:
        frame.paste(frame_color, (0, bars, W, H - bars))
    else:
        frame.paste(frame_color, (0, 0, W, H))
    buf = io.BytesIO()
    frame.save(buf, 'JPEG', quality=90)

    # video_frames=1 保持旧「图片型」夹具（--pause=yes / image-display-duration
    # 场景）；>1 时生成多帧真实视频流（mpv 判为 Video 而非 Image，内封 ASS 的
    # sub-text 才会暴露，供像素采样类真机断言使用）。
    # 字幕块排在视频帧之前：多帧视频时避免 demuxer 直到解析完整段视频帧
    # 才看到 tc=0 的字幕块（真机实测 250 帧末尾字幕块会延迟 5s+ 才解码）。
    # ---- 多 Cluster 交织（v1.0.21 首句丢失复现需要）----
    # 旧实现把所有块塞进 tc=0 的单 Cluster：mpv 重建字幕解码器后重读字幕包
    # 是 Cluster 粒度的，单 Cluster 里所有字幕包永远可重取，任何「重建丢句」
    # 都测不出来。真实 MKV 每 ~5s 一个 Cluster、字幕包与视频交织；这里按
    # cluster_ms（默认 2s）切分视频帧并把字幕块归入其时间码所在的 Cluster，
    # 复现「首句字幕包在更早 Cluster、重建后拿不到」的真实结构。
    # video_frames<=1 仍保持旧单 Cluster 图片夹具，既有用例行为完全不变。
    clusters = []   # [(tc_ms, [blocks...])]
    if video_frames <= 1:
        blocks = []
        for i, text in enumerate(events):
            style = event_styles[i] if event_styles and i < len(event_styles) else 'Default'
            layer = event_layers[i] if event_layers and i < len(event_layers) else 0
            blocks.append(_block_group(2, text, read_order=i, style=style,
                                       layer=layer))
        for j, spec in enumerate(extra_subs):
            for i, text in enumerate(spec.get('events') or ()):
                blocks.append(_block_group(3 + j, text, read_order=i))
        blocks.append(_block_group(1, buf.getvalue()))
        clusters.append((0, blocks))
    else:
        dt = max(1, 1000 // fps)
        cluster_ms = 2000
        frames_per_cluster = max(1, cluster_ms // dt)
        n_clusters = (video_frames + frames_per_cluster - 1) // frames_per_cluster
        buckets = [[] for _ in range(n_clusters)]

        def put_block(track_no, text, read_order, tc, dur, style='Default',
                      layer=0):
            k = min(int(tc // cluster_ms), n_clusters - 1)
            buckets[k].append(_block_group(track_no, text, read_order=read_order,
                                           style=style, layer=layer,
                                           timecode_ms=tc - k * cluster_ms,
                                           duration_ms=dur))

        # ⚠ 字幕块必须先于本簇的视频帧写入（与上面单簇分支同一理由）：
        #   mpv 暂停在首帧 / 起播早期只顺序 demux 到当前播放点附近，字幕块若排在
        #   同簇 50 帧视频之后，起播 ~2s 内（含暂停首帧）sub-text 恒为空、
        #   字幕层不渲染 —— v1.0.22 E2E 39 项失败的根因。
        for i, text in enumerate(events):
            style = event_styles[i] if event_styles and i < len(event_styles) else 'Default'
            layer = event_layers[i] if event_layers and i < len(event_layers) else 0
            tc = event_times[i] if event_times and i < len(event_times) else 0
            dur = event_durs[i] if event_durs and i < len(event_durs) else 60000
            put_block(2, text, i, tc, dur, style=style, layer=layer)
        for j, spec in enumerate(extra_subs):
            times = sec_event_times if j == 0 else None
            durs = sec_event_durs if j == 0 else None
            for i, text in enumerate(spec.get('events') or ()):
                tc = times[i] if times and i < len(times) else 0
                dur = durs[i] if durs and i < len(durs) else 60000
                put_block(3 + j, text, i, tc, dur)
        for i in range(video_frames):
            k = i // frames_per_cluster
            # 块时间码是相对 Cluster 起点的（Matroska 规范）
            buckets[k].append(_block_group(1, buf.getvalue(), duration_ms=dt,
                                           timecode_ms=(i * dt) - k * cluster_ms))
        clusters = [(k * cluster_ms, buckets[k]) for k in range(n_clusters)
                    if buckets[k]]

    cluster_els = b''.join(
        _el('1F43B675', _u('E7', tc) + b''.join(blks))
        for tc, blks in clusters)

    # Segment 用 8 字节 unknown size，省得回填长度；mpv/ffmpeg 都接受。
    segment = (bytes.fromhex('18538067') + b'\x01' + b'\xff' * 7
               + _el('1549A966', info) + tracks + cluster_els)
    with open(path, 'wb') as f:
        f.write(ebml + segment)
    return path


if __name__ == '__main__':
    import sys
    out = sys.argv[1] if len(sys.argv) > 1 else 'internal-ass.mkv'
    bar = int(sys.argv[2]) if len(sys.argv) > 2 else 0
    import os
    build(out, bars=bar)
    print('WROTE %s bytes=%d bars=%d' % (out, os.path.getsize(out), bar))
