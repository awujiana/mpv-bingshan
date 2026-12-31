#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""sub-style-repro-firstline.py —— 真机复现：初次打开双语视频丢首句中字。

用户报障（v1.0.21）：初次打开视频、脚本自动处理（转预设样式）时，第一句
双语字幕的中字整句丢失（只剩日文），跳回去重播中字才恢复。

脚本头部注释记录的 mpv 行为：「解码器重建后新解码器拿不到已消费的包 →
当前句丢失；外挂侥幸（sub_preload 全量重载），内封必然中招。」

复现变量：
  * SUBSTYLE_FL_COLORED=1 —— 中文轨彩色（触发自动预设套用，写入
    sub-ass-style-overrides → 解码器重建落在第一句事件显示期内）；
  * SUBSTYLE_FL_TIGHT_DEMUX=1 —— 限制 demuxer 队列（--demuxer-max-bytes/
    --demuxer-max-back-bytes），模拟真实片源上「队列已滑过首句字幕包」，
    重建后新解码器拿不到包的条件。小夹具全文件都在队列里时侥幸不丢。

判据（sub-style-probe-firstline.lua）：
  firstline-both-bands-visible   首检链落定后画面须有 ≥2 条白字带（中上日下）

用法：C:\\Python314\\python.exe tools/sub-style-repro-firstline.py
"""
import importlib.util
import os
import re
import subprocess
import sys
import tempfile

PORTABLE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MPV = os.path.join(os.path.dirname(PORTABLE), 'mpv.exe')
PROBE = os.path.join(PORTABLE, 'tools', 'sub-style-probe-firstline.lua')
STATE_FILE = os.path.join(PORTABLE, 'uosc-subtitle-style-state.json')
PRESET_FILE = os.path.join(PORTABLE, 'uosc-subtitle-style-preset.json')

spec = importlib.util.spec_from_file_location(
    'mkvmod', os.path.join(PORTABLE, 'tools', 'sub-style-mkv-fixture.py'))
mkvmod = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mkvmod)


def run_one(tag, colored, tight_demux, workdir):
    watch_dir = os.path.join(workdir, 'watch_' + tag)
    os.makedirs(watch_dir, exist_ok=True)
    for p in (STATE_FILE, PRESET_FILE):
        if os.path.exists(p):
            os.remove(p)

    fixture = os.path.join(workdir, 'firstline-%s.mkv' % tag)
    mkvmod.build(
        fixture, bars=0,
        lang='chi',
        primary_ass='&H0000FFFF' if colored else '&H00FFFFFF',
        events=('会合 待ち合わせ场景中文字幕测试行',),
        extra_subs=[{'lang': 'jpn',
                     'events': ('まちあわせ　マッチングテスト',)}],
        video_frames=375, fps=25)
    print('fixture: %s (%d bytes) colored=%s tight_demux=%s'
          % (fixture, os.path.getsize(fixture), colored, tight_demux))

    log_path = os.path.join(workdir, 'firstline-%s-log.txt' % tag)
    cmd = [
        MPV,
        '--script=' + PROBE,
        '--vo=gpu', '--ao=null',
        '--sid=1', '--secondary-sid=2',
        '--watch-later-dir=' + watch_dir,
        '--save-position-on-quit=no', '--no-resume-playback',
        '--msg-level=all=info', fixture,
    ]
    if tight_demux:
        # 模拟真实片源：demuxer 队列只留很小的回看窗口，首句字幕包早已
        # 被挤出队列 —— 重建后的新解码器拿不到已消费的包
        cmd[-1:-1] = ['--demuxer-max-bytes=8MiB',
                      '--demuxer-max-back-bytes=256KiB']
    env = dict(os.environ)
    env['SUBSTYLE_FL_PRESET'] = '1' if colored else ''
    env['SUBSTYLE_FL_APPLY'] = '1'
    print('RUN(%s):' % tag, ' '.join(cmd))
    with open(log_path, 'w') as log:
        proc = subprocess.run(cmd, cwd=os.path.dirname(MPV), stdout=log,
                              stderr=subprocess.STDOUT, timeout=120, env=env)
    text = open(log_path, encoding='utf-8', errors='replace').read()
    print('mpv(%s) exit=%d' % (tag, proc.returncode))

    fails, summary = 0, None
    for line in text.splitlines():
        if ' PROBE ' not in line:
            continue
        print(line)
        if ' FAIL ' in line:
            fails += 1
        m = re.search(r'SUMMARY pass=(\d+) fail=(\d+)', line)
        if m:
            summary = line
            fails += int(m.group(2))
    if fails:
        print('---- TL timeline (writes vs loss) ----')
        for line in text.splitlines():
            if line.startswith('TL '):
                print(line)
        print('---- mpv log tail ----')
        print('\n'.join(text.splitlines()[-25:]))
    print('RESULT %s: %s' % (tag, 'REPRO_EMPTY' if fails else 'ALL_OK'))
    return fails


def main():
    workdir = tempfile.mkdtemp(prefix='substyle-firstline-')
    colored = os.environ.get('SUBSTYLE_FL_COLORED') == '1'
    tight = os.environ.get('SUBSTYLE_FL_TIGHT_DEMUX') == '1'
    fails = run_one('main', colored, tight, workdir)
    return 1 if fails else 0


if __name__ == '__main__':
    sys.exit(main())
