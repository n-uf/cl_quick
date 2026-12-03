#!/usr/bin/env python3
"""Builds docs/design/next-features-sketch.html (one self-contained page) from sketch-base.css, sketch-symbols.svg and this file.

    python3 docs/design/src/build-next-features.py

sketch-base.css is the look of waiting-on-you-actions-sketch.html (the chat window, the list, the rows); the CSS below adds only
what this page needs. Sample names and folders only.
"""
import os

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "next-features-sketch.html")
base_css = open(os.path.join(HERE, "sketch-base.css")).read()
symbols = open(os.path.join(HERE, "sketch-symbols.svg")).read()

EXTRA_SYMBOLS = (
    '<svg width="0" height="0" style="position:absolute" aria-hidden="true"><defs>'
    '<symbol id="i-micf" viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.3" stroke-linecap="round" stroke-linejoin="round">'
    '<rect x="6" y="2" width="4" height="7.5" rx="2" fill="currentColor"/><path d="M3.8 7.6a4.2 4.2 0 0 0 8.4 0M8 11.8V14"/></symbol>'
    '<symbol id="i-ck" viewBox="0 0 12 12" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round"><path d="M2.5 6.4l2.4 2.4 4.6-5"/></symbol>'
    '<symbol id="i-ar" viewBox="0 0 10 10" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round"><path d="M3.5 2l3 3-3 3"/></symbol>'
    '</defs></svg>'
)

EXTRA_CSS = r"""
/* ---------- this page ---------- */
.cw,.cw.barc,.lst.x{max-width:none;flex:none}
.cwrap{justify-content:flex-start;width:max-content;min-width:100%}
.sw{-webkit-overflow-scrolling:touch}
.sk h2.sec{font-size:19px;margin:0 0 6px}
.sk .secno{font:700 11px var(--mono);letter-spacing:.1em;color:var(--acc);display:block;margin-bottom:2px}
.sk a{color:var(--acc)}
.sk h3.o{display:flex;align-items:center;flex-wrap:wrap;gap:4px 0;margin:26px 0 4px;font-size:15px}
.sk h3.o .ol{display:inline-block;margin-right:8px;padding:1px 9px;border-radius:5px;font:700 11px var(--mono);letter-spacing:.08em;color:var(--acc);box-shadow:inset 0 0 0 1px var(--acc)}
.sk h3.o .rec,.sk h3.o .alt,.sk h3.o .alt2{margin-left:8px}
.to{max-width:112ch;font-size:13px;color:var(--soft);margin:0 0 12px}
.to b{color:var(--text)}
.nav{display:flex;flex-wrap:wrap;gap:6px 8px;margin:0 0 14px}
.nav a{display:inline-block;padding:2px 9px;border-radius:6px;background:var(--chip);color:var(--soft);text-decoration:none;font-size:12.5px}
.reply{width:100%;max-width:116ch}
.reply td,.reply th{padding:6px 14px 6px 0;font-size:13px}
.reply td:first-child{white-space:nowrap}
.reply .w{display:inline-block;padding:0 7px;border-radius:5px;background:rgba(48,209,88,.16);color:#7ee2a0;font:600 12px var(--mono)}
.reply .w.n{background:var(--chip);color:var(--soft)}
.facts{max-width:118ch}
.facts li{margin:6px 0}
.facts .src{display:block;font-size:11.5px;color:var(--muted)}
.facts .src a{word-break:break-all}
.ok{color:#7ee2a0}.no{color:#ff9a8a}.wn{color:#ffb84d}
.cw .kb{font:10.5px var(--mono);padding:0 4px;background:rgba(250,249,245,.1);border-radius:4px;color:var(--soft)}
.cw.cl2w{width:520px}

/* key hints on keys and in the hint line (the keys' own compact style) */
.bt .kh{margin-left:6px;font:500 10.5px var(--font);color:var(--muted);letter-spacing:.02em}
.bt.pri .kh{color:rgba(28,28,27,.55)}
.bt.dim{opacity:.38}
.bt.hold{position:relative;overflow:hidden}
.bt.hold i{position:absolute;left:0;top:0;bottom:0;background:rgba(28,28,27,.2)}
.bt.hold span{position:relative}
.bt.arm{background:rgba(250,249,245,.88);color:#1c1c1b;box-shadow:0 0 0 2px rgba(255,184,77,.8)}
.bt.letter .kh{font-family:var(--mono);color:var(--soft);background:rgba(250,249,245,.14);border-radius:3px;padding:0 4px;margin-left:6px}
.bt.pri.letter .kh{background:rgba(28,28,27,.12);color:#1c1c1b}
.lf.hl{gap:12px;justify-content:flex-start;white-space:nowrap;overflow:hidden;height:30px}
.lf.hl .it{display:inline-flex;align-items:center;gap:5px}
.lf.hl .sp{flex:1}
.lf.hl .dm{color:var(--muted);opacity:.7}
.lf .sa2{color:var(--soft)}
.sh .sa{color:var(--soft);font-size:11.5px;margin-right:10px}
.rw .xx{width:14px;height:14px;color:var(--muted);flex:none;margin-right:6px}
.rnote.q{color:var(--soft)}
.rnote .wd{color:#ffb84d}
.rnote .gd{color:#7ee2a0}

/* a question's choices */
.ch2{display:flex;align-items:flex-start;gap:8px;margin:3px 0 0;padding:4px 8px;border-radius:6px;background:rgba(250,249,245,.04);font-size:12.5px;line-height:18px;color:var(--soft)}
.ch2 i.mk{flex:none;width:11px;height:11px;margin-top:3.5px;border-radius:50%;box-shadow:inset 0 0 0 1.4px var(--muted)}
.ch2 i.mk.sq{border-radius:3px}
.ch2 .n{flex:none;font:10.5px/18px var(--mono);color:var(--muted);width:11px;text-align:center}
.ch2 b{font-weight:600;color:var(--text)}
.ch2 .d2{color:var(--muted)}
.ch2.on{background:rgba(250,249,245,.12);box-shadow:inset 0 0 0 1px rgba(250,249,245,.28)}
.ch2.on i.mk{box-shadow:inset 0 0 0 1.4px var(--text);background:radial-gradient(circle,var(--text) 0 3px,transparent 3.5px)}
.ch2.on i.mk.sq{background:var(--text);box-shadow:inset 0 0 0 1.4px var(--text)}
.ch2.on i.mk.sq::after{content:"";display:block;width:5px;height:3px;margin:2.5px 0 0 2.2px;border-left:1.6px solid #1c1c1b;border-bottom:1.6px solid #1c1c1b;transform:rotate(-45deg)}
.ch2.hl{background:rgba(250,249,245,.08)}
.tf{margin:3px 0 0;min-height:26px;padding:4px 9px;border-radius:6px;background:var(--code);box-shadow:inset 0 0 0 1px var(--line);font:12.5px/18px var(--font);color:var(--muted)}
.tf.on{color:var(--text);box-shadow:inset 0 0 0 1px rgba(250,249,245,.34)}
.tf .cr{display:inline-block;width:1px;height:14px;background:var(--text);vertical-align:-2px;margin-left:1px}
.qp{margin:8px 0 0;padding:6px 9px 7px;border-radius:8px;background:rgba(250,249,245,.04)}
.qp .qh{display:flex;align-items:center;gap:8px;font-size:12.5px;line-height:20px;color:var(--text);margin-bottom:2px}
.qp .qh .ch{font:600 11px/17px var(--font);padding:0 6px;border-radius:5px;background:rgba(250,249,245,.1);color:var(--soft);flex:none}
.qp .qh .mu{margin-left:auto;font-size:11.5px;color:var(--muted);flex:none}
.qp.done{padding:4px 9px}
.qp.done .qh{margin:0;font-size:12px;color:var(--muted)}
.qp.done .qh b{color:var(--soft);font-weight:600}
.qp.done .qh svg{width:11px;height:11px;color:#7ee2a0;flex:none}
.rcnt{font-size:11.5px;color:var(--muted);margin-left:auto}
.rftk{display:flex;align-items:center;gap:8px;margin-top:9px}
.rftk .sp{flex:1}
.rftk .rht{font-size:11.5px;line-height:15px;color:var(--muted)}
.tag-ok{background:rgba(48,209,88,.18);color:#7ee2a0}
.cmp{font-size:12.5px;max-width:112ch}

/* the bottom of the chat window: field, note row, the keys */
.cw.ftw{padding:10px 0 0;border-radius:20px}
.cw.ftw .c-ft{margin:0 10px 10px}
.cw.ftw .c-u{margin:0 18px 10px auto;max-width:82%}
.cw.ftw .c-sp{flex:1}
.c-fx .pr{color:var(--soft);opacity:.72}
.c-fx .tx{color:var(--text)}
.c-fx .cr{display:inline-block;width:1px;height:17px;background:var(--text);vertical-align:-3px;margin-left:1px}
.c-cr .c-ib{position:relative}
.c-cr .c-ib.on{background:rgba(217,119,87,.24);color:#f4b49a;box-shadow:inset 0 0 0 1px rgba(232,135,95,.4)}
.c-cr .c-ib .mb{position:absolute;right:0;bottom:-1px;font:700 8.5px/10px var(--font);color:var(--muted);letter-spacing:.03em;display:inline-flex;align-items:center;gap:1px}
.c-cr .c-ib.on .mb{color:#f4b49a}
.c-cr .c-ib .mb i{display:inline-block;width:3px;height:3px;border-radius:50%;background:currentColor}
.c-cr .c-ib .md{position:absolute;right:3px;bottom:3px;width:4px;height:4px;border-radius:50%;background:var(--muted)}
.c-send.lit{background:rgba(250,249,245,.88);color:#1c1c1b}
.c-send.lit.w{width:auto;padding:0 10px;font:600 12px var(--font);gap:6px;display:inline-flex;align-items:center}
.mt{display:inline-flex;align-items:flex-end;gap:2px;height:12px;margin:0 2px 0 0}
.mt i{width:3px;border-radius:1px;background:#f4b49a}
.tipb{align-self:flex-end;margin:6px 12px 8px auto;padding:3px 9px;border-radius:6px;background:#3b3b38;box-shadow:0 0 0 1px rgba(250,249,245,.14);font:11.5px/16px var(--font);color:var(--text);white-space:nowrap;width:max-content;max-width:calc(100% - 24px)}
.tipb .kb{margin-left:2px}
.nr.lis{padding:0 2px 6px;min-height:22px}
.nr.lis .d{background:#f4845f;animation:none}
.nr.lis .d.g{background:var(--green)}
.c-ft.holding{box-shadow:inset 0 0 0 1px rgba(232,135,95,.55)}
.grid+.grid,.grid+.fig,.fig+.grid{margin-top:30px}
.nr .kb{margin:0 2px}

/* a menu, as the system draws a pop-up's */
.pm{display:inline-block;vertical-align:top;width:268px;padding:5px 0;border-radius:9px;background:#3b3b38;box-shadow:0 0 0 1px rgba(250,249,245,.16),0 14px 34px rgba(0,0,0,.5);font:12.5px/22px var(--font);color:var(--text)}
.pm .mi{display:flex;align-items:center;gap:6px;height:22px;margin:0 5px;padding:0 8px 0 20px;border-radius:5px;position:relative;white-space:nowrap}
.pm .mi.ck::before{content:"\2713";position:absolute;left:7px;font-size:11px}
.pm .mi .tg2{margin-left:auto;font-size:11px;color:var(--muted)}
.pm .mi.hi{background:#0a7aff;color:#fff}
.pm .mi.hi .tg2{color:rgba(255,255,255,.75)}
.pm .mi svg{width:9px;height:9px;margin-left:auto;flex:none}
.pm .mi .tg2+svg{margin-left:4px}
.pm .mh{margin:5px 13px 1px;font:700 10px/16px var(--mono);letter-spacing:.08em;color:var(--muted)}
.pm .ms{height:1px;margin:4px 0;background:rgba(250,249,245,.12)}
.pm .mn{margin:3px 13px 2px;font:11px/15px var(--font);color:var(--muted);white-space:normal}
.pmw{display:flex;align-items:flex-start;gap:3px}
.pm.sub{width:232px}

/* the Settings window's look, drawn at the real 600 pt card width: keycap segments, pop-up, switch */
.sg{width:600px;max-width:none;padding:2px 18px;border-radius:12px;background:#2a2a28;box-shadow:inset 0 0 0 1px rgba(255,255,255,.08);font:12.5px/18px var(--font);color:#e9e7df}
.sg .tl{padding:10px 0 4px;font-size:11.5px;color:#9c9a92}
.sg .gl{display:grid;grid-template-columns:104px minmax(0,1fr);column-gap:10px;padding:8px 0;border-top:1px solid rgba(255,255,255,.07)}
.sg .gl.f{border-top:0}
.sg .gl>.lb{line-height:28px;white-space:nowrap}
.sg .gc{min-width:0}
.sg .gcl{display:flex;align-items:center;gap:10px;min-height:28px;flex-wrap:nowrap;white-space:nowrap}
.sg .gcl+.gcl{margin-top:7px}
.sg .nt{margin-top:7px;font-size:11px;line-height:15px;color:#9c9a92}
.kc{display:inline-flex;padding:2px;border-radius:8px;background:#1d1d1c;box-shadow:inset 0 1px 2px rgba(0,0,0,.6),0 1px 0 rgba(255,255,255,.06);gap:1px}
.kc i{font-style:normal;display:block;height:24px;padding:0 11px;line-height:24px;border-radius:6px;background:linear-gradient(#5c5c56,#4a4a45);color:#e9e7df;font-size:11.5px;box-shadow:inset 0 1px 0 rgba(255,255,255,.12),0 1px 1px rgba(0,0,0,.4)}
.kc i.on{background:linear-gradient(#66665f,#53534d);box-shadow:inset 0 2px 0 #ff9a66,inset 0 3px 0 rgba(255,255,255,.1),0 1px 1px rgba(0,0,0,.4)}
.pp{display:inline-flex;align-items:center;gap:7px;height:28px;padding:0 9px 0 12px;border-radius:7px;background:linear-gradient(#5c5c56,#4a4a45);box-shadow:inset 0 1px 0 rgba(255,255,255,.12),0 1px 1px rgba(0,0,0,.4);font-size:11.5px;color:#e9e7df;white-space:nowrap}
.pp svg{width:9px;height:9px;opacity:.8}
.pp.mu{color:#9c9a92}
.sw2{display:inline-block;width:34px;height:22px;padding:3px;border-radius:7px;background:#1d1d1c;box-shadow:inset 0 1px 2px rgba(0,0,0,.6)}
.sw2 b{display:block;width:14px;height:16px;border-radius:5px;background:linear-gradient(#66665f,#53534d);box-shadow:inset 0 1px 0 rgba(255,255,255,.12)}
.sw2.on b{margin-left:14px;background:linear-gradient(#66665f,#53534d)}
.sw2.on b::after{content:"";display:block;width:6px;height:6px;margin:5px auto;border-radius:50%;background:#30d158;box-shadow:0 0 5px #30d158}
.sg .jl{display:flex;align-items:center;gap:12px;height:28px;color:#9c9a92;font-size:11.5px}
.sg .jl u{color:#e9e7df;text-decoration-color:#ff9a66;text-underline-offset:3px}
.sg .ib{border-radius:8px;background:#1d1d1c;box-shadow:inset 0 1px 3px rgba(0,0,0,.6);padding:9px 12px;color:#e9e7df;overflow:hidden}
.sg .ib span{display:block;line-height:15px}
.sg .ifoot{display:flex;justify-content:space-between;margin-top:7px;font-size:11px;color:#9c9a92}
.sg .nw{background:rgba(255,159,10,.13);border-radius:6px;box-shadow:0 0 0 1px rgba(255,159,10,.5)}
.sg .nw2{box-shadow:0 0 0 1.5px rgba(255,184,77,.85);border-radius:7px}
.rule{position:relative;margin:0 0 0 0}
.mark{display:inline-block;margin:0 0 0 8px;padding:0 7px;border-radius:5px;font:600 11px/17px var(--mono);background:rgba(255,184,77,.16);color:#ffb84d}
.bar{display:flex;align-items:center;gap:8px;margin:8px 0 0;font:11.5px var(--font);color:var(--muted)}
.bar .z{display:inline-flex;flex-wrap:wrap;max-width:100%;border-radius:5px;overflow:hidden;font:600 10.5px/20px var(--mono)}
.bar .z i{font-style:normal;display:block;padding:0 9px;white-space:normal;flex:1 1 auto}
.bar .z .a{background:rgba(250,249,245,.12);color:var(--soft)}
.bar .z .b{background:rgba(217,119,87,.3);color:#f4b49a}
.grid.tight{gap:20px 22px}
.fig.n1{max-width:100%}
.verdict.three{grid-template-columns:repeat(auto-fit,minmax(300px,1fr))}
.swh{display:none;font-size:11px;color:var(--muted);margin:-4px 0 6px}
@media (max-width:620px){.reply td:first-child{white-space:normal}.swh{display:block}}
"""

# ---------------------------------------------------------------- helpers

def bt(label, cls="", hint=""):
    h = f'<span class="kh">{hint}</span>' if hint else ""
    return f'<span class="bt {cls}">{label}{h}</span>'

def holdkey(label, hint, pct):
    return f'<span class="bt pri hold"><i style="width:{pct}%"></i><span>{label}<span class="kh">{hint}</span></span></span>'

def row(name, tag, tagcls="", keys="", l2="", meta="", cv="", sel=False, dot="", extra="", go=False, clear=False):
    cls = "rw" + (" sel" if sel else "") + (" go" if go else "")
    xx = '<svg class="xx"><use href="#i-x"/></svg>' if clear else ""
    return (f'<div class="{cls}"><div class="ro2"><i class="d {dot}"></i><div class="rm"><div class="rl1"><span class="nm">{name}</span>'
            f'<span class="tg {tagcls}">{tag}</span><span class="rsp"></span><span class="rks">{keys}</span></div>'
            f'<div class="rl2">{l2}<span class="rmt">{meta}</span>{xx}<svg class="cv {cv}"><use href="#i-cv"/></svg></div></div></div>{extra}</div>')

def mono(t, more=""):
    m = f'<span style="color:var(--muted)">&nbsp;{more}</span>' if more else ""
    return f'<span class="rsm mono">{t}{m}</span>'

def txt(t):
    return f'<span class="rsm ">{t}</span>'

def hints(*items, clear_all=False):
    """The list's hint line: each item is (key, words); a plain string is a muted word group."""
    out = []
    for it in items:
        if isinstance(it, str):
            out.append(f'<span class="it dm">{it}</span>')
        else:
            k, w = it
            out.append(f'<span class="it"><span class="kb">{k}</span> {w}</span>')
    return f'<div class="lf hl">{"".join(out)}</div>'

def lst(rows, head="2 need you", rest="&middot; 4 waiting", foot="", clearall=True):
    ca = '<span class="sa">Clear all</span>' if clearall else ""
    return ('<div class="sw"><div class="cwrap"><div class="cw barc" style="padding:6px"><div class="lst x">'
            f'<div class="sh"><i class="d"></i><b>{head}</b> {rest}<span class="sp"></span>{ca}<svg class="cv open"><use href="#i-cv"/></svg></div>'
            f'<div class="sc">{rows}</div>{foot}</div></div></div></div>')

def fig(label, sub, body, cap="", cls=""):
    c = f'<figcaption class="cp">{cap}</figcaption>' if cap else ""
    s = f"<span>{sub}</span>" if sub else ""
    return f'<figure class="fig {cls}"><div class="t">{label}{s}</div><div class="swh">Real size: swipe sideways</div>{body}{c}</figure>'

CHIP = '<span class="c-ch"><i></i>Main <svg><use href="#i-cv"/></svg></span>'
TRK = ('<span class="c-trk">Haiku<span class="bars"><i class="on" style="height:5px"></i><i style="height:8px"></i><i style="height:11px"></i>'
       '<i style="height:14px"></i></span><span class="vs"></span>Low<span class="bars"><i class="on" style="height:5px"></i><i style="height:7px"></i>'
       '<i style="height:10px"></i><i style="height:12px"></i><i style="height:14px"></i></span><span class="c-ib"><svg><use href="#i-kbd"/></svg></span></span>')

def micb(on=False, badge="", dictdot=False, fill=None, dotbadge=False):
    ic = "i-micf" if (on if fill is None else fill) else "i-mic"
    b = ""
    if badge:
        b = f'<span class="mb">{badge}{"<i></i>" if dotbadge else ""}</span>'
    d = '<span class="md"></span>' if dictdot else ""
    return f'<span class="c-ib {"on" if on else ""}"><svg><use href="#{ic}"/></svg>{b}{d}</span>'

def send(lit=False, words=""):
    if words:
        return f'<span class="c-send lit w">{words}</span>'
    return f'<span class="c-send {"lit" if lit else ""}"><svg><use href="#i-send"/></svg></span>'

def footer(field='<span style="color:var(--muted)">Reply&hellip;</span>', note="", mic=None, snd=None, tip="", bubble="", holding=False):
    mic = mic if mic is not None else micb()
    snd = snd if snd is not None else send()
    tp = f'<div class="tipb">{tip}</div>' if tip else ""
    bb = f'<div class="c-u">{bubble}</div>' if bubble else ""
    return (f'<div class="sw"><div class="cwrap"><div class="cw ftw">{bb}<div class="c-ft{" holding" if holding else ""}"><div class="c-fx">{field}</div>{note}'
            f'<div class="c-cr">{CHIP}{TRK}<span class="c-sp"></span>{mic}{snd}</div></div>{tp}</div></div></div>')

def note(words, d="", extra=""):
    return f'<div class="nr lis"><i class="d {d}"></i><span>{words}</span>{extra}</div>'

def meter(h=(4, 9, 6, 11)):
    return '<span class="mt">' + "".join(f'<i style="height:{x}px"></i>' for x in h) + "</span>"

# Settings window pieces
def seg(items, sel):
    return '<span class="kc">' + "".join(f'<i class="{"on" if t == sel else ""}">{t}</i>' for t in items) + "</span>"

def pop(t, muted=False):
    return f'<span class="pp {"mu" if muted else ""}">{t}<svg><use href="#i-cv"/></svg></span>'

def swt(on=True):
    return f'<span class="sw2 {"on" if on else ""}"><b></b></span>'

def gl(label, lines, nt="", first=False):
    ls = "".join(f'<div class="gcl">{l}</div>' for l in lines)
    n = f'<div class="nt">{nt}</div>' if nt else ""
    return f'<div class="gl {"f" if first else ""}"><div class="lb">{label}</div><div class="gc">{ls}{n}</div></div>'

ENGINES = ["Automatic", "On this Mac", "macOS Dictation"]
LANG_FOLLOW = pop("Follow keyboard")

def chat_card(voice_lines, voice_note="", box_h=108, extra_rows="", links=True):
    return ('<div class="sw"><div class="sg"><div class="tl">What new chats start with. Changes apply to new chats; open chats keep theirs.</div>'
            + gl("Model", [seg(["Haiku 5.5", "Sonnet 5.5", "Opus 5.5", "Fable 5.2"], "Opus 5.5")], first=True)
            + gl("Thinking", [seg(["Off", "Low", "Medium", "High", "Extra", "Max"], "Medium")])
            + gl("Links and search", [swt(True)], "Claude can open links and search the web. Pages count toward your usage.")
            + gl("Voice input", voice_lines, voice_note)
            + extra_rows
            + '<div class="gl"><div class="lb">Instructions</div><div class="gc"><div class="gcl"><span class="jl">Built in &middot; <u>Custom</u></span></div>'
            + f'<div class="ib" style="height:{box_h}px;margin-top:7px"><span>Answer in Ukrainian unless I write in another language.</span>'
            + '<span>Prefer tables when comparing things.</span><span>Keep code comments short.</span></div>'
            + '<div class="ifoot"><span>Built-in text is sent first, then yours. Applies to new chats.</span><span>118 / 1,000</span></div></div></div>'
            + '</div></div>')

def app_card(dict_extra=""):
    return ('<div class="sw"><div class="sg">'
            + gl("Shortcut", [seg(["&#8997;Space", "^&#8997;Space", "^&#8679;Space", "^Space", "&#8984;Space", "Other&hellip;", "Off"], "^Space")], first=True)
            + gl("Dictation", [seg(["Shows text first", "Sends at once"], "Shows text first")],
                 "Return after dictation shows the text; Return again sends it.")
            + dict_extra + '</div></div>')

# ---------------------------------------------------------------- sections

def section_keys():
    s = []
    s.append('<section class="step" id="keys"><span class="secno">1 &middot; KEYS A / B / C</span><h2 class="sec">Allow and Deny from the keyboard</h2>')
    s.append('<p class="to">Today the open list takes <span class="kb">&uarr;</span> <span class="kb">&darr;</span> (choose a row, on to the next page at the end), '
             '<span class="kb">Space</span> (open or close the row), <span class="kb">Return</span> (Open the session) and <span class="kb">Esc</span> (close the list; a second Esc hides the chat). '
             'Allow is live only on an opened row whose whole request is on screen. This adds keys for Allow and Deny and shows every key on the key it works.</p>')
    s.append('<div class="box"><h2>THE SAFETY RULES, THE SAME FOR EVERY OPTION</h2><ul>'
             '<li><b>Return is never Allow.</b> It stays Open. No single key (and no bare letter) can run a command or refuse one.</li>'
             '<li><b>Only on an opened row with its whole request on screen</b>, the rule Allow already has for a click. Anywhere else the key does nothing, and the row says why in one quiet line (&ldquo;Show all 34 lines first&rdquo;).</li>'
             '<li><b>A held key does not repeat</b>, and a key is for the request drawn at that moment: a row that moves, a new request, or a changed one never takes a key pressed for another (the digest the click already carries).</li>'
             '<li><b>Hints sit on the chosen row only</b>, and only the keys that work right now are shown; a key that cannot work yet shows no hint and is dimmed.</li>'
             '<li><b>The keys work only while the list has the keyboard</b> (from a click on the strip until Esc), never while typing in the field.</li></ul></div>')

    # ----- A
    s.append('<h3 class="o"><span class="ol">KEYS A</span>Chords on an opened request<span class="rec">RECOMMENDED</span></h3>')
    s.append('<p class="to"><b>&#8984;&#8617; Allow, &#8984;&#9003; Deny</b>, both on an opened, fully visible permission row; Return stays Open. A request that carries a warning tag (force push, rm -rf) '
             'needs <b>&#8984;&#8617; held for 0.6 s</b>, with a fill running across the key. <b>Trade-off:</b> two chords to learn, one press each; a stray finger cannot fire one, because it takes the &#8984; and an opened request.</p>')
    A = []
    rows1 = (row("website", "Needs permission", "", bt("Open", "q", "&#8617;") + '<span class="kgap"></span>' + bt("Deny") + bt("Allow", "pri"), mono("npm test -- --run"),
                 "Main &middot; Terminal &middot; 12 min", sel=True)
             + row("api", "Needs permission", "", bt("Open", "q") + '<span class="kgap"></span>' + bt("Deny") + bt("Allow", "pri"), mono("Edit src/app.ts"), "Main &middot; Terminal &middot; 7 min")
             + row("dashboard", "Question", "", bt("Open"), txt("Which database should the API use?"), "Work &middot; Terminal &middot; 3 min")
             + row("mobile", "Finished", "g", bt("Open", "q"), txt("Added the sign-in screen and its tests."), "Main &middot; Terminal &middot; 1 min", dot="o", clear=True))
    A.append(fig("1A &middot; A ROW CHOSEN, CLOSED", "the list has the keyboard",
                 lst(rows1, "3 need you", "&middot; 4 waiting", hints(("&uarr;&darr;", "choose"), ("Space", "read the request"), ("&#8617;", "Open session"), ("Esc", "close"))),
                 "The chosen row has a ring and its <b>Open &#8617;</b> hint. Deny and Allow show no hint: they need the request opened first. Other rows carry no hints."))
    rows2 = row("website", "Needs permission", "", bt("Open", "q", "&#8617;") + '<span class="kgap"></span>' + bt("Deny", "", "&#8984;&#9003;") + bt("Allow", "pri", "&#8984;&#8617;"),
                mono("npm test -- --run"), "Main &middot; Terminal &middot; 12 min", sel=True, cv="open",
                extra='<div class="rdt"><div class="rlb">Command</div><div class="rcbx"><div class="rcb"><div class="cl">npm test -- --run</div></div></div>'
                      '<div class="rfc">Claude says it does: <i>Run the unit tests once.</i> &middot; Folder website &middot; Mode: asks before changes</div></div>')
    rows2 += row("api", "Needs permission", "", bt("Open", "q") + '<span class="kgap"></span>' + bt("Deny") + bt("Allow", "pri"), mono("Edit src/app.ts"), "Main &middot; Terminal &middot; 7 min")
    A.append(fig("1B &middot; OPENED, ALL ON SCREEN", "Allow and Deny are live",
                 lst(rows2, "3 need you", "&middot; 4 waiting", hints(("&#8984;&#8617;", "Allow"), ("&#8984;&#9003;", "Deny"), ("&#8617;", "Open session"), ("Space", "close request"), ("Esc", "close list"))),
                 "Both keys light and show their chord. After <b>&#8984;&#8617;</b> the key reads Sending&hellip;, then the row says Allowed and the ring moves to the next row. The hint line only ever lists what works."))
    rows3 = row("website", "Needs permission", "", bt("Open", "q", "&#8617;") + '<span class="kgap"></span>' + bt("Deny", "dim") + bt("Allow", "pri dim"),
                mono("cat &gt; scripts/release.sh &hellip;", "34 lines"), "Main &middot; Terminal &middot; 12 min", sel=True, cv="open",
                extra='<div class="rdt"><div class="rlb">Command <span>34 lines</span></div><div class="rcbx"><div class="rcb" style="max-height:114px"><div class="cl">cat &gt; scripts/release.sh &lt;&lt;&#39;EOF&#39;</div><div class="cl">#!/usr/bin/env bash</div><div class="cl">set -euo pipefail</div>'
                      '<div class="cl">VERSION=&quot;${1:?usage: release.sh &lt;version&gt;}&quot;</div><div class="cl">cd &quot;$(dirname &quot;$0&quot;)/..&quot;</div><div class="cl">echo &quot;Checking the working tree&quot;</div></div>'
                      '<div class="rmore">Show all 34 lines</div></div><div class="rnote"><span class="wd">Read it all first.</span> Allow and Deny work once every line is shown.</div></div>')
    A.append(fig("1C &middot; OPENED, NOT ALL ON SCREEN", "34 lines, six shown",
                 lst(rows3, "1 needs you", "&middot; 1 waiting", hints(("S", "Show all 34 lines"), ("&#8617;", "Open session"), ("Space", "close request"), ("Esc", "close list"))),
                 "Both keys are dimmed and carry no hint; pressing the chord does nothing but make the line under the box say why. &ldquo;Show all&rdquo; is also a key (<b>S</b>, on an opened row only), so the whole read can be done from the keyboard."))
    rows4 = row("repo", "Force push", "fl", bt("Open", "q", "&#8617;") + '<span class="kgap"></span>' + bt("Deny", "", "&#8984;&#9003;") + holdkey("Allow", "hold &#8984;&#8617;", 58),
                mono("git push --force origin main"), "Main &middot; Terminal &middot; 2 min", sel=True, cv="open",
                extra='<div class="rdt"><div class="rlb">Command</div><div class="rcbx"><div class="rcb"><div class="cl">git push --force origin main</div></div></div>'
                      '<div class="rnote"><span class="wd">Overwrites main on the remote.</span> Hold &#8984;&#8617; to allow; let go to stop.</div></div>')
    A.append(fig("1D &middot; A WARNED REQUEST", "the key fills while held",
                 lst(rows4, "1 needs you", "&middot; 1 waiting", hints(("hold &#8984;&#8617;", "Allow"), ("&#8984;&#9003;", "Deny"), ("&#8617;", "Open session"), ("Esc", "close list"))),
                 "Warned requests are the few where a slip costs most, so Allow needs a deliberate hold (the fill is the only feedback needed). Letting go early cancels. Deny stays one chord."))
    s.append('<div class="grid">' + "".join(A) + '</div>')
    s.append('<table class="tbl" style="margin:16px 0 0"><tr><th>To do this</th><th>Press</th><th>Notes</th></tr>'
             '<tr><td>Choose a row</td><td><span class="kb">&uarr;</span> <span class="kb">&darr;</span></td><td>unchanged; pages at the ends</td></tr>'
             '<tr><td>Read the request</td><td><span class="kb">Space</span></td><td>unchanged; <span class="kb">S</span> shows all lines of a long one</td></tr>'
             '<tr><td>Allow</td><td><span class="kb">&#8984;&#8617;</span></td><td>opened row, whole request shown; a warned request needs the chord held 0.6 s</td></tr>'
             '<tr><td>Deny</td><td><span class="kb">&#8984;&#9003;</span></td><td>same conditions; never repeats</td></tr>'
             '<tr><td>Open the session</td><td><span class="kb">Return</span></td><td>unchanged; on every row; never Allow</td></tr>'
             '<tr><td>Clear a row</td><td><span class="kb">&#9003;</span></td><td>finished and failed rows only (the small &times; on hover does the same); a permission or question row is never cleared by a key</td></tr>'
             '<tr><td>Clear all</td><td>click only</td><td>no key: it removes rows you have not looked at</td></tr>'
             '<tr><td>Close the list</td><td><span class="kb">Esc</span></td><td>unchanged; a second Esc hides the chat</td></tr></table>')
    s.append('<p class="to" style="margin-top:8px">&#8984;&#8617; and &#8984;&#9003; are free in the chat today (Return sends the message and &#8984;&#9003; is only the text field&rsquo;s own delete to the line start, which the list does not need while it has the keyboard). To check in the build.</p>')

    # ----- B
    s.append('<h3 class="o"><span class="ol">KEYS B</span>Arm, then confirm<span class="alt">ALTERNATIVE</span></h3>')
    s.append('<p class="to"><b>&#8984;&#8617;</b> arms Allow: the key turns amber and reads &ldquo;Press &#8984;&#8617; again to allow&rdquo; for 3 s; the second press sends, anything else (or the wait) disarms. Deny stays one chord. '
             '<b>Trade-off:</b> the safest against a wrong chord, two presses for every Allow (slow for a person who allows a few dozen a day).</p>')
    rowsB = row("website", "Needs permission", "", bt("Open", "q", "&#8617;") + '<span class="kgap"></span>' + bt("Deny", "", "&#8984;&#9003;") + '<span class="bt arm">&#8984;&#8617; again<span class="kh">3 s</span></span>',
                mono("npm test -- --run"), "Main &middot; Terminal &middot; 12 min", sel=True, cv="open",
                extra='<div class="rdt"><div class="rlb">Command</div><div class="rcbx"><div class="rcb"><div class="cl">npm test -- --run</div></div></div></div>')
    s.append('<div class="grid">' + fig("1E &middot; ARMED", "after the first &#8984;&#8617;", lst(rowsB, "1 needs you", "&middot; 1 waiting", hints(("&#8984;&#8617;", "allow now"), ("any other key", "cancel"))),
                                        "One extra press buys a second look; it is the same press for a harmless <span class=\"mono\">ls</span> as for a deploy, which is why A holds only the warned ones.") + '</div>')
    s[-1] = s[-1].replace('<span class="mono">ls</span>', '<code>ls</code>')

    # ----- C
    s.append('<h3 class="o"><span class="ol">KEYS C</span>Single letters<span class="alt2">NOT RECOMMENDED</span></h3>')
    s.append('<p class="to"><b>A</b> allows, <b>D</b> denies, on the opened row. The fastest. <b>Trade-off:</b> the open list is where the keyboard is, and the field is next to it: a letter typed a moment too late, or a word begun while a request arrives and the ring jumps, lands on a live key. It breaks the first safety rule, so it is drawn only to be refused.</p>')
    rowsC = row("website", "Needs permission", "", bt("Open", "q", "&#8617;") + '<span class="kgap"></span>' + bt("Deny", "letter", "D") + bt("Allow", "pri letter", "A"),
                mono("npm test -- --run"), "Main &middot; Terminal &middot; 12 min", sel=True)
    s.append('<div class="grid">' + fig("1F &middot; LETTERS", "", lst(rowsC, "1 needs you", "&middot; 1 waiting", hints(("A", "Allow"), ("D", "Deny"), ("&#8617;", "Open session"))), "") + '</div>')
    s.append('<div class="verdict"><div><span class="h g">RECOMMENDED: KEYS A</span>Chords on an opened, fully visible request, a held chord for warned ones, hints only on the chosen row, <span class="kb">S</span> to show all, <span class="kb">&#9003;</span> to clear a finished row. Reply <b>keys A</b>, <b>keys B</b> or <b>keys C</b>.</div></div>')
    s.append('</section>')
    return "".join(s)


def section_answer():
    s = []
    s.append('<section class="step" id="answer"><span class="secno">2 &middot; ANSWER A / B / C</span><h2 class="sec">Answering a session&rsquo;s question from cl_quick</h2>')
    s.append('<div class="box"><h2>FEASIBILITY FOR CLAUDE CODE 2.1.335: YES, TRIED LIVE</h2><ul class="facts">'
             '<li><b>Documented.</b> A hook that runs before a tool, or when Claude Code is about to ask for permission, can answer the multiple-choice question tool by allowing the call and handing back the original <code>questions</code> plus an <code>answers</code> object (question text &rarr; the chosen option&rsquo;s label; several labels joined with commas; a typed answer goes in as its own text). &ldquo;Returning allow alone is not sufficient&rdquo; for these tools.'
             '<span class="src">Hooks reference: <a href="https://code.claude.com/docs/en/hooks">code.claude.com/docs/en/hooks</a>, <i>PreToolUse &#9656; Tools that require user interaction</i>, the <i>AskUserQuestion</i> input table (the <code>answers</code> field) and <i>PermissionRequest decision control</i> (<code>updatedInput</code>: &ldquo;AskUserQuestion and ExitPlanMode need this field&rdquo;). Agent SDK, <a href="https://code.claude.com/docs/en/agent-sdk/user-input">user-input</a>: the answer format and free text. The <a href="https://code.claude.com/docs/en/changelog">changelog</a> dates it to 2.1.85, so it is long settled by 2.1.335.</span></li>'
             '<li><b>Tried here, Claude Code 2.1.335, a real terminal session</b> (a scratch folder, the cheapest model, four short runs). '
             '<span class="ok">(1)</span> Both events fire for the question, with the whole question and its options; the before-tool one also has <code>tool_use_id</code>, the permission one has none. '
             '<span class="ok">(2)</span> Before-tool hook, allow + <code>answers</code>: no dialog was ever drawn; Claude printed &ldquo;Answered Claude&rsquo;s questions: Which color? &rarr; Blue&rdquo; and went on with that answer. '
             '<span class="ok">(3)</span> <b>Permission-request hook that waits 8 s, then allows with <code>answers</code>: the question dialog was on screen in the terminal first, then closed by itself when the answer came</b> (&ldquo;Allowed by PermissionRequest hook&rdquo;) and Claude used the answer. So the terminal dialog stays usable while the app waits, exactly as it does for a permission today. '
             '<span class="wn">Not tried:</span> a typed answer, several choices, several questions in one call, someone answering in the terminal first (the helper&rsquo;s existing status-file check handles that for permissions), a plan (ExitPlanMode), the Claude app&rsquo;s Code tab.</li>'
             '<li><b>Why cl_kit leaves them out.</b> No technical reason is given, only caution: the helper stops at once for these two tools because they are &ldquo;a question and a plan, not plain permissions; not tried live&rdquo;, and it can only print allow or deny, never an answer. '
             '<span class="src">Vendor/cl_kit-v26.12.0/Auth/WaitingAsk.swift:68 and :111 (<code>$tool != (AskUserQuestion|ExitPlanMode)</code>), Auth/README.md:121, CHANGELOG.md:45, Checks/ask/main.swift:409 (a check that they are never asked). The app already reads such a request: Sources/WaitingText.swift:228, :333, :346 (the question and each option).</span></li>'
             '<li><b>What it takes.</b> <span class="ok">No new Claude Code entry:</span> the one permission entry already has no matcher, so it already receives the question and the helper only has to stop leaving. '
             'In cl_kit (shared with cl_audit): lift the early exit; a third answer word that carries the chosen answers beside the digest; the helper checks each answer is one of the shown labels (or typed text) and prints the original <code>questions</code> plus <code>answers</code>. Claude Code validates a hook&rsquo;s changed input and refuses the call when the tool rejects it, so a malformed answer would deny the question, not guess. '
             'In cl_quick: the form below, and the first-run Allow dialog gets one more plain clause. The promise &ldquo;cl_quick never answers a question for you&rdquo; (waiting-on-you-actions-sketch, B8) is broken, so this needs its own yes. Terminal sessions only, as now.</li>'
             '<li><b>Limits to design around.</b> The helper waits at most its cap (120 s unless the install says otherwise, 5 to 540 s): a question left longer is answered in the session as today, and the row says so. A question can have 1 to 4 questions of 2 to 4 options each; the dialog always also offers a typed answer.</li></ul></div>')

    s.append('<h3 class="o"><span class="ol">ANSWER A</span>Answer in the opened row, then Send<span class="rec">RECOMMENDED</span></h3>')
    s.append('<p class="to">The opened question row becomes a small form with the same choices the session shows: a click (or the digit key, 1 to 4) picks an option, <b>&#8984;&#8617; or the Send key</b> delivers. '
             'Nothing is sent by picking, so a mis-click costs nothing. A question with several questions shows them one under another and Send waits until each has an answer. '
             'The first Send in a session has no extra dialog (the one yes was given in Settings).</p>')
    F = []
    # 2a: one question, one choice
    qa = row("dashboard", "Question", "", bt("Open", "q", "&#8617;") + bt("Send", "pri dim", "&#8984;&#8617;"), txt("Which database should the API use?"), "Work &middot; Terminal &middot; 3 min", sel=True, cv="open",
             extra='<div class="rdt"><div class="qp"><div class="qh"><span class="ch">Database</span><span>Which database should the API use?</span><span class="mu">pick one</span></div>'
                   '<div class="ch2"><i class="mk"></i><span class="n">1</span><span><b>Postgres</b> <span class="d2">&middot; Related data; needs a server</span></span></div>'
                   '<div class="ch2"><i class="mk"></i><span class="n">2</span><span><b>SQLite</b> <span class="d2">&middot; One file, nothing to run</span></span></div>'
                   '<div class="ch2"><i class="mk"></i><span class="n">3</span><span><b>MySQL</b> <span class="d2">&middot; Already used by dashboard</span></span></div>'
                   '<div class="tf">Or type your own answer&hellip;</div></div>'
                   '<div class="rfc">Folder dashboard &middot; Claude is waiting for this answer in the session</div></div>')
    F.append(fig("2A &middot; ONE QUESTION, ONE CHOICE", "opened, nothing picked yet", lst(qa, "1 needs you", "&middot; 1 waiting", hints(("1&ndash;3", "pick"), ("&#8984;&#8617;", "Send (after a pick)"), ("&#8617;", "Open session"), ("Esc", "close list"))),
                 "Send is dimmed until a choice is made. The typed answer is always there, as in the session. The digits are the session&rsquo;s own numbers."))
    qa2 = row("dashboard", "Question", "", bt("Open", "q", "&#8617;") + bt("Send", "pri", "&#8984;&#8617;"), txt("Which database should the API use?"), "Work &middot; Terminal &middot; 3 min", sel=True, cv="open",
              extra='<div class="rdt"><div class="qp"><div class="qh"><span class="ch">Database</span><span>Which database should the API use?</span><span class="mu">pick one</span></div>'
                    '<div class="ch2"><i class="mk"></i><span class="n">1</span><span><b>Postgres</b> <span class="d2">&middot; Related data; needs a server</span></span></div>'
                    '<div class="ch2 on"><i class="mk"></i><span class="n">2</span><span><b>SQLite</b> <span class="d2">&middot; One file, nothing to run</span></span></div>'
                    '<div class="ch2"><i class="mk"></i><span class="n">3</span><span><b>MySQL</b> <span class="d2">&middot; Already used by dashboard</span></span></div>'
                    '<div class="tf">Or type your own answer&hellip;</div></div>'
                    '<div class="rnote">Sends &ldquo;SQLite&rdquo; to the session. Claude continues with it; it cannot be taken back.</div></div>')
    F.append(fig("2B &middot; A CHOICE MADE", "Send lit", lst(qa2, "1 needs you", "&middot; 1 waiting", hints(("&#8984;&#8617;", "Send &ldquo;SQLite&rdquo;"), ("1&ndash;3", "change"), ("&#8617;", "Open session"), ("Esc", "close list"))),
                 "The chosen option is filled; a single question sends as soon as Send is pressed. The line under the choices says plainly what goes and that it is final."))
    # several questions
    qm = row("api", "Question", "", bt("Open", "q", "&#8617;") + bt("Send", "pri dim", "&#8984;&#8617;"), txt("Which database should the API use?", ) .replace("</span>", " <span style=\"color:var(--muted)\">+2 more</span></span>"), "Main &middot; Terminal &middot; 4 min", sel=True, cv="open",
             extra='<div class="rdt"><div class="qp done"><div class="qh"><svg><use href="#i-ck"/></svg><span class="ch">Database</span><span>Answered: <b>Postgres</b></span></div></div>'
                   '<div class="qp"><div class="qh"><span class="ch">Features</span><span>Which features should the first release include?</span><span class="mu">pick several</span></div>'
                   '<div class="ch2 on"><i class="mk sq"></i><span class="n">1</span><span><b>Sign-in</b> <span class="d2">&middot; Email and password</span></span></div>'
                   '<div class="ch2 on"><i class="mk sq"></i><span class="n">2</span><span><b>Reports</b> <span class="d2">&middot; A weekly summary</span></span></div>'
                   '<div class="ch2"><i class="mk sq"></i><span class="n">3</span><span><b>Billing</b> <span class="d2">&middot; Needs a payment provider</span></span></div>'
                   '<div class="ch2"><i class="mk sq"></i><span class="n">4</span><span><b>Export</b> <span class="d2">&middot; CSV and PDF</span></span></div></div>'
                   '<div class="qp done"><div class="qh"><span class="ch">Hosting</span><span>Where will it run? <span style="color:var(--muted)">not answered yet</span></span></div></div>'
                   '<div class="rftk"><span class="rht">2 of 3 answered. Send waits for the last one.</span></div></div>')
    F.append(fig("2C &middot; SEVERAL QUESTIONS", "one answered, one multiple, one waiting", lst(qm, "1 needs you", "&middot; 1 waiting", hints(("1&ndash;4", "tick"), ("Tab", "next question"), ("&#8984;&#8617;", "Send (all answered)"), ("Esc", "close list"))),
                 "Square marks for &ldquo;pick several&rdquo;, round for one. An answered question folds to one line with a tick. Several choices go to the session as one answer, the way it takes them."))
    qf = row("scripts", "Question", "", bt("Open", "q", "&#8617;") + bt("Send", "pri", "&#8984;&#8617;"), txt("The migration needs a decision I can&rsquo;t make from the code&hellip;"), "Main &middot; Terminal &middot; 3 min", sel=True, cv="open",
             extra='<div class="rdt"><div class="rlb">Claude asks <span>no options: a typed answer</span></div><div class="rqt">The migration needs a decision I can&rsquo;t make from the code. The old table keeps two kinds of rows: archived ones and live ones. Should the archived rows be copied to the new table or left behind?</div>'
                   '<div class="tf on" style="margin-top:6px;min-height:44px">Copy them, but mark each one as archived.<span class="cr"></span></div></div>')
    F.append(fig("2D &middot; A QUESTION WITH NO OPTIONS", "typed answer", lst(qf, "1 needs you", "&middot; 1 waiting", hints(("&#8984;&#8617;", "Send"), ("&#8617;", "new line"), ("Esc", "close list"))),
                 "While the field has focus Return makes a new line (and Esc leaves the field first); Send is <b>&#8984;&#8617;</b> or the key. The text goes as typed."))
    s.append('<div class="grid">' + "".join(F) + '</div>')

    # after / fallback states
    st = (row("dashboard", "Question", "", '<span class="st">Sending&hellip;</span>', txt("Which database should the API use? <span style=\"color:var(--muted)\">&middot; SQLite</span>"), "Work &middot; Terminal &middot; 3 min", go=True)
          + row("dashboard", "Answered", "ok", '<span class="st">Answered from cl_quick, Claude continues</span>', txt("Which database should the API use? <span style=\"color:var(--muted)\">&middot; SQLite</span>"), "Work &middot; Terminal &middot; 3 min", dot="g", go=True)
          + row("api", "Answered in the session", "g", '<span class="st">gone in a moment</span>', txt("Which features should the first release include?"), "Main &middot; Terminal &middot; 5 min", dot="o", go=True)
          + row("docs", "Question", "", bt("Open", "", "&#8617;") + bt("Copy question", "q"), txt("Where will it run?"), "Main &middot; Claude app &middot; 2 min",
                extra='<div class="rdt"><div class="rnote">cl_quick can&rsquo;t send an answer to a session that runs in the Claude app. Open it, or copy the question and its options.</div></div>', cv="open")
          + row("tools", "Question", "", bt("Open", "", "&#8617;") + bt("Copy question", "q"), txt("Should the cache be cleared first?"), "Main &middot; Terminal &middot; 3 min",
                extra='<div class="rdt"><div class="rnote">Waited 2 minutes for an answer here. The question is still open in the session.</div></div>', cv="open"))
    s.append('<div class="grid"><div class="fig"><div class="t">2E &middot; AFTER SEND, AND WHEN IT CAN&rsquo;T BE ANSWERED HERE<span>five rows</span></div>'
             + lst(st, "1 needs you", "&middot; 5 waiting", "", clearall=True)
             + '<figcaption class="cp"><b>Sending&hellip;</b> then <b>Answered</b> (green tag, gone after a few seconds). <b>Answered in the session</b> when the person got there first (the helper sees the session move on, as it does for a permission). '
               'A session in the Claude app, or a wait that ran out (the helper&rsquo;s cap), shows <b>Open</b> and <b>Copy question</b>: the same fallback as ANSWER C, so nothing is ever lost.</figcaption></div></div>')

    s.append('<h3 class="o"><span class="ol">ANSWER B</span>Option keys on the closed row, one click answers<span class="alt">ALTERNATIVE</span></h3>')
    s.append('<p class="to">The earlier B8 idea: up to four small keys beside Open, one per option, a click answers at once. <b>Trade-off:</b> the fastest for a plain single choice; a mis-click sends an answer Claude acts on, there is no review step, and it cannot show a long question or several answers. It would be the same helper work as A, with less of the form. Several-choice and typed questions fall back to A or Open.</p>')
    qb = (row("api", "Question", "", bt("Open", "q") + '<span class="kgap"></span>' + bt("Postgres", "q") + bt("SQLite", "q") + bt("MySQL", "q"), txt("Which database should the API use?"), "Main &middot; Terminal &middot; 3 min", sel=True)
          + row("docs", "Question", "", bt("Open"), txt("The migration needs a decision I can&rsquo;t make&hellip;"), "Main &middot; Terminal &middot; 2 min"))
    s.append('<div class="grid">' + fig("2F &middot; OPTION KEYS", "the closed list, 500 pt", lst(qb, "2 need you", "&middot; 2 waiting", ""),
                                        "A first row with three short options answers with a click. The second is a typed question, so Open only. A long option name is cut, so the person can&rsquo;t read what they are sending.") + '</div>')

    s.append('<h3 class="o"><span class="ol">ANSWER C</span>No answering: Open, and copy the question<span class="alt">THE FALLBACK, ALSO WITHIN A AND B</span></h3>')
    s.append('<p class="to">Keep cl_quick from ever answering. The opened row shows the question and its options as today (read-only), with <b>Open</b> and a new <b>Copy question</b> (the question and its options as plain text, for pasting into the chat or a note). <b>Trade-off:</b> no kit change and no new promise to break, but the answer is still typed in the terminal. It is also what A falls back to when a question can&rsquo;t be answered here (2E).</p>')
    qc = row("dashboard", "Question", "", bt("Open", "", "&#8617;") + bt("Copy question", "q"), txt("Which database should the API use?"), "Work &middot; Terminal &middot; 3 min", sel=True, cv="open",
             extra='<div class="rdt"><div class="qb"><div class="qh"><span class="ch">Database</span><span>Which database should the API use?</span><span class="mu">pick one</span></div>'
                   '<div class="op"><i></i><b>Postgres</b><span class="t2">Related data; needs a server</span></div><div class="op"><i></i><b>SQLite</b><span class="t2">One file, nothing to run</span></div>'
                   '<div class="op"><i></i><b>MySQL</b><span class="t2">Already used by dashboard</span></div></div>'
                   '<div class="rfc">Folder dashboard &middot; Answer it in the session; cl_quick never types into a session</div></div>')
    s.append('<div class="grid">' + fig("2G &middot; READ-ONLY, WITH COPY", "", lst(qc, "1 needs you", "&middot; 1 waiting", hints(("&#8617;", "Open session"), ("C", "Copy question"), ("Esc", "close list"))), "") + '</div>')
    s.append('<div class="verdict"><div><span class="h g">RECOMMENDED: ANSWER A</span>It is feasible and tried live, the same single entry and helper carry it, and the review step (pick, then Send) keeps a mis-click harmless. It needs a cl_kit change, one more clause in the first-run dialog and its own yes. '
             'Reply <b>answer A</b>, <b>answer B</b> or <b>answer C</b>. (A and B both include the fallback of C.)</div>'
             '<div><span class="h">OPEN QUESTIONS</span>(1) The wait: a question is read slower than a command, so raise the helper&rsquo;s cap for questions (up to 9 minutes is allowed) or keep 2 minutes and fall back? (2) Plans (ExitPlanMode) answer the same way (approve or keep planning) and could follow later, not drawn here. (3) The Claude app&rsquo;s Code tab stays out until it is tried live.</div></div>')
    s.append('</section>')
    return "".join(s)


def section_language():
    s = []
    s.append('<section class="step" id="language"><span class="secno">3 &middot; LANGUAGE A / B / C &middot; WHERE A / B</span><h2 class="sec">A fixed language for voice input</h2>')
    s.append('<div class="box"><h2>WHAT THE TWO ENGINES CAN DO</h2><ul class="facts">'
             '<li><b>On this Mac</b> (Apple SpeechTranscriber): cl_quick chooses the language itself. Checked on this Mac: <b>45 locales, 9 installed</b>, in 24 languages plus a multi-language one for India: Bangla, Cantonese, Chinese (3 regions), English (9), French (4), German (3), Gujarati, Hindi, Italian (2), Japanese, Kannada, Kashmiri, Korean, Maithili, Malayalam, Marathi, Nepali, Odia, Portuguese (2), Punjabi, Spanish (4), Tamil, Telugu, Urdu. The nine installed are the English ones. A missing language is Apple&rsquo;s own download (cl_quick never bundles one).</li>'
             '<li><b>macOS Dictation</b>: 54 languages listed on this Mac, among them the 22 that On this Mac lacks: Arabic, Catalan, Czech, Danish, Greek, Finnish, Hebrew, Croatian, Hungarian, Indonesian, Malay, Norwegian, Dutch, Polish, Romanian, <b>Russian</b>, Slovak, Swedish, Thai, Turkish, <b>Ukrainian</b>, Vietnamese. '
             '<span class="wn">But cl_quick cannot choose Dictation&rsquo;s language:</span> it starts Dictation for the field (Sources/Dictation.swift) and Dictation speaks the language <i>it</i> is set to, a system preference (here <code>DictationIMPreferredLanguageIdentifiers</code> = en_GB, changed in System Settings &#9656; Keyboard &#9656; Dictation). Not tried: whether Dictation also switches with the keyboard. So a fixed Ukrainian can make cl_quick use Dictation, but not make Dictation understand Ukrainian.</li>'
             '<li><b>Today</b> (Sources/Voice.swift:6, :160): the language is the current keyboard&rsquo;s, else the first preferred language; Automatic uses On this Mac when it supports it and has it, else Dictation.</li></ul></div>')

    # where
    s.append('<h3 class="o"><span class="ol">WHERE A</span>Language on the engine line; nothing else added to the Chat page<span class="rec">RECOMMENDED</span></h3>')
    s.append('<p class="to">The Chat page is 658 of 666 pt. The pop-up is drawn <b>on the engine keys&rsquo; own line</b>, to their right (the keys end near 330 pt of the 446 pt the row has), so Voice input stays one line, the page does not grow, and the Instructions box keeps its seven lines. It carries no label of its own: &ldquo;Follow keyboard&rdquo; says what it is, and its menu is headed &ldquo;Voice language&rdquo;. The quiet line about an engine that can&rsquo;t run stays as it is, under the keys, shown only then.</p>')
    G = []
    G.append(fig("3A &middot; TODAY", "General &#9656; Chat, 600 pt card", chat_card([seg(ENGINES, "Automatic")]), "Voice input is the three keys. The language is whatever the keyboard says."))
    G.append(fig("3B &middot; WHERE A", "General &#9656; Chat", chat_card([seg(ENGINES, "Automatic") + '<span class="nw2">' + LANG_FOLLOW + '</span>']),
                 "Same height as today: 658 pt. The pop-up sits beside the keys (outlined here only to point at it)."))
    s.append('<div class="grid">' + "".join(G) + '</div>')
    s.append('<h3 class="o"><span class="ol">WHERE B</span>A second line in the Chat page, the Instructions box one line shorter<span class="alt">ALTERNATIVE</span></h3>')
    s.append('<p class="to">If the pop-up should carry a label and say which engine it will get, give it a line of its own: <b>+35 pt</b>. To stay inside 666 pt the Instructions box goes from 108 to 78 pt (five lines instead of seven, <b>&minus;30 pt</b>): 658 + 35 &minus; 30 = <b>663 of 666</b>, 3 pt of room (to measure in the build with the app&rsquo;s own render check). <b>Trade-off:</b> room for the words &ldquo;uses macOS Dictation&rdquo; beside the choice, at the price of a shorter box and almost no spare height.</p>')
    s.append('<div class="grid">' + fig("3C &middot; WHERE B", "a second line, shorter box",
                                         chat_card([seg(ENGINES, "Automatic"), '<span style="color:#e9e7df">Language</span>' + pop("Ukrainian") + '<span style="color:#9c9a92;font-size:11px">uses macOS Dictation</span>'], box_h=78),
                                         "The engine word sits beside the choice, so the quiet &ldquo;can&rsquo;t run here&rdquo; line is not needed. The price is the shorter box.") + '</div>')

    # menu
    s.append('<h3 class="o"><span class="ol">LANGUAGE A</span>One pop-up: Follow keyboard, then every language with the engine it gets<span class="rec">RECOMMENDED</span></h3>')
    s.append('<p class="to"><b>Follow keyboard</b> stays the default and means today&rsquo;s behaviour. The menu has two groups, so each language&rsquo;s engine is stated by where it sits: <b>On this Mac</b> (languages cl_quick can really fix; those not installed yet say &ldquo;downloads first&rdquo;) and <b>macOS Dictation</b> (picking one makes cl_quick use Dictation for it, and says Dictation&rsquo;s own language is set in System Settings, with a key that opens that page). '
             'Languages with several regions open a short sub-menu. Which engine a language gets also follows the engine keys: with <i>On this Mac</i> chosen the Dictation group is dimmed, with <i>macOS Dictation</i> chosen every language is listed there. <b>Trade-off:</b> the complete list and the honest engine word, at the price that the Dictation group is a promise cl_quick can only keep by checking: it reads Dictation&rsquo;s language and says &ldquo;Dictation is set to English (UK), not Ukrainian&rdquo; when they differ (the preference&rsquo;s key is not a published setting, to check).</p>')
    menu = ('<div class="pmw"><div class="pm"><div class="mi">Follow keyboard</div><div class="ms"></div><div class="mh">ON THIS MAC</div>'
            '<div class="mi hi">English<svg><use href="#i-ar"/></svg></div><div class="mi">Spanish<svg><use href="#i-ar"/></svg></div><div class="mi">French<svg><use href="#i-ar"/></svg></div><div class="mi">German<svg><use href="#i-ar"/></svg></div>'
            '<div class="mi">Italian<svg><use href="#i-ar"/></svg></div><div class="mi">Portuguese<svg><use href="#i-ar"/></svg></div><div class="mi">Chinese<svg><use href="#i-ar"/></svg></div><div class="mi">Japanese<span class="tg2">downloads first</span></div>'
            '<div class="mi">Korean<span class="tg2">downloads first</span></div><div class="mi">Hindi<span class="tg2">downloads first</span></div><div class="mi">More&hellip;<svg><use href="#i-ar"/></svg></div>'
            '<div class="ms"></div><div class="mh">MACOS DICTATION</div><div class="mi">Russian</div><div class="mi">Ukrainian</div><div class="mi">Polish</div><div class="mi">Dutch</div><div class="mi">Turkish</div><div class="mi">More&hellip;<svg><use href="#i-ar"/></svg></div>'
            '<div class="ms"></div><div class="mn">Dictation speaks the language it is set to in System Settings.</div><div class="mi">Open Dictation settings&hellip;</div></div>'
            '<div class="pm sub"><div class="mi">English (Australia)<span class="tg2">installed</span></div><div class="mi">English (Canada)<span class="tg2">installed</span></div><div class="mi">English (India)<span class="tg2">installed</span></div>'
            '<div class="mi">English (Ireland)<span class="tg2">installed</span></div><div class="mi">English (New Zealand)<span class="tg2">installed</span></div><div class="mi">English (Singapore)<span class="tg2">installed</span></div>'
            '<div class="mi">English (South Africa)<span class="tg2">installed</span></div><div class="mi ck">English (United Kingdom)<span class="tg2">installed</span></div><div class="mi">English (United States)<span class="tg2">installed</span></div></div></div>')
    mic_unavail = ('<div class="grid">' + fig("3D &middot; THE POP-UP OPEN", "Chat &#9656; Voice input, language A", '<div class="sw" style="padding-top:12px">' + menu + '</div>',
                    "The highlighted row (the pointer) is on English; its regions open beside it with their state. The tick marks the choice. Region defaults when a language has several: the Mac&rsquo;s preferred language&rsquo;s region, else the first.", cls="wide") + '</div>')
    s.append(mic_unavail)

    # table
    s.append('<table class="tbl cmp" style="margin:14px 0 0"><tr><th>Language chosen</th><th>Engine: Automatic</th><th>Engine: On this Mac</th><th>Engine: macOS Dictation</th></tr>'
             '<tr><td>Follow keyboard</td><td colspan="3">as today: the keyboard&rsquo;s language, then the first preferred language</td></tr>'
             '<tr><td>English (UK), installed</td><td>On this Mac</td><td>On this Mac</td><td>Dictation (its own language)</td></tr>'
             '<tr><td>Spanish (Spain), not installed</td><td>Dictation this time, download started</td><td>On this Mac, installs first and waits</td><td>Dictation (its own language)</td></tr>'
             '<tr><td>Ukrainian</td><td>Dictation</td><td>not available: the quiet line says so, Dictation is used</td><td>Dictation (its own language)</td></tr></table>')

    # B and C
    s.append('<h3 class="o"><span class="ol">LANGUAGE B</span>Only the languages cl_quick can fix<span class="alt">ALTERNATIVE</span></h3>')
    s.append('<p class="to">The menu lists only the 24 On this Mac languages. No Dictation group, no promise about Dictation&rsquo;s own language; Russian and Ukrainian stay with Follow keyboard and System Settings. <b>Trade-off:</b> every entry does exactly what it says, but the two languages the operator uses most are not in the list.</p>')
    menuB = ('<div class="pm" style="width:230px"><div class="mi ck">Follow keyboard</div><div class="ms"></div><div class="mi">English<svg><use href="#i-ar"/></svg></div><div class="mi">Spanish<svg><use href="#i-ar"/></svg></div>'
             '<div class="mi">French<svg><use href="#i-ar"/></svg></div><div class="mi">German<svg><use href="#i-ar"/></svg></div><div class="mi">Japanese</div><div class="mi">More&hellip;<svg><use href="#i-ar"/></svg></div>'
             '<div class="ms"></div><div class="mn">Other languages: macOS Dictation, set in System Settings.</div></div>')
    s.append('<div class="grid">' + fig("3E &middot; LANGUAGE B", "", '<div class="sw" style="padding-top:12px">' + menuB + '</div>', "") + '</div>')
    s.append('<h3 class="o"><span class="ol">LANGUAGE C</span>A with a quick switch on the mic<span class="alt2">ADDS TO A</span></h3>')
    s.append('<p class="to">A right-click on the mic (a click with &#8997;) opens the same list for this chat only: switching from English to Ukrainian for one message without a visit to Settings. The choice lasts until the chat is new, and the mic&rsquo;s code (below) changes with it. <b>Trade-off:</b> the quickest for people who speak two languages in a day; one more hidden gesture, so the menu also stays reachable from Settings.</p>')
    micmenu = ('<div class="pm" style="width:210px"><div class="mh">VOICE LANGUAGE, THIS CHAT</div><div class="mi ck">Follow keyboard</div><div class="mi">English (United Kingdom)</div><div class="mi">Ukrainian</div><div class="mi">Russian</div><div class="ms"></div><div class="mi">More&hellip;<svg><use href="#i-ar"/></svg></div><div class="mi">Voice settings&hellip;</div></div>')
    s.append('<div class="grid">' + fig("3F &middot; LANGUAGE C", "right-click on the mic", '<div class="sw" style="padding-top:12px">' + micmenu + '</div>', "") + '</div>')

    # mic indicator
    s.append('<h3 class="o"><span class="ol">THE MIC</span>How it shows the language<span class="rec">WITH A AND C</span></h3>')
    s.append('<p class="to">With Follow keyboard the mic is exactly as today (a tiny muted dot at its corner when the next start uses Dictation). With a fixed language it carries a two-letter code at its lower right (<b>EN</b>, <b>UK</b>); a language that goes to Dictation has a small dot after the code. The tooltip says it in full, and while listening the note row under the field names the language and the engine.</p>')
    M = []
    M.append(fig("3G &middot; FOLLOW KEYBOARD", "unchanged", footer(mic=micb(), tip="Dictation <span class=\"kb\">&#8984;D</span>"), "The tooltip as today."))
    M.append(fig("3H &middot; FIXED ENGLISH (UK)", "at rest", footer(mic=micb(badge="EN"), tip="Voice: English (United Kingdom), on this Mac &middot; <span class=\"kb\">&#8984;D</span>"), "Code on the mic. Hidden when the language is Follow keyboard."))
    M.append(fig("3I &middot; FIXED UKRAINIAN", "at rest, goes to Dictation", footer(mic=micb(badge="UK", dotbadge=True), tip="Voice: Ukrainian, macOS Dictation &middot; <span class=\"kb\">&#8984;D</span>"),
                 "Code plus the dot that already means Dictation."))
    M.append(fig("3J &middot; LISTENING", "Ukrainian, Dictation",
                 footer(field='<span class="pr">Підсумуй результати тестів&hellip;</span><span class="cr"></span>', note=note("Listening &middot; Ukrainian &middot; macOS Dictation &middot; <span class=\"kb\">&#8984;D</span> stops") ,
                        mic=micb(on=True, badge="UK", dotbadge=True), snd=send()),
                 "The words under the field name the language and the engine; the mic is lit, as for Dictation today."))
    s.append('<div class="grid">' + "".join(M) + '</div>')
    s.append('<div class="verdict"><div><span class="h g">RECOMMENDED</span><b>language A</b> (the pop-up with both groups and the honest Dictation line), <b>where A</b> (on the engine line, the page does not grow), with the mic code and, if wanted, the quick switch of C. '
             'Reply <b>language A</b>, <b>language B</b> or <b>language C</b>, and <b>where A</b> or <b>where B</b>.</div>'
             '<div><span class="h">TO CHECK BEFORE BUILDING</span>Whether Dictation follows the keyboard when its own language list has several; whether its preferred-language preference can be read safely to warn when it differs (not a published setting); what &ldquo;UK&rdquo; reads as to a person who thinks of the country (the code is the language&rsquo;s own, so a tooltip carries the name).</div></div>')
    s.append('</section>')
    return "".join(s)


def section_hold():
    s = []
    s.append('<section class="step" id="hold"><span class="secno">4 &middot; HOLD A / B / C</span><h2 class="sec">Hold to talk, send on release</h2>')
    s.append('<p class="to">Today <span class="kb">&#8984;D</span> and the mic button toggle voice input (a stop waits up to half a second for the last words). This adds a second way: hold a key while you speak, let go and the message is sent. Both engines support it: SpeechTranscriber stops and delivers its last words, Dictation is ended at its input method as the stop already does.</p>')
    s.append('<div class="box"><h2>WHAT HOLDING DOES, THE SAME FOR EVERY OPTION</h2><ul>'
             '<li><b>A tap still toggles</b> as today. A press held for <b>0.35 s</b> becomes hold-to-talk: from then, letting go ends it. Nothing changes before that moment, so no one who only taps notices a difference.</li>'
             '<li><b>Release sends</b> the message the field now holds (what was typed before, plus what was said), with the pictures in it. If nothing new was heard, <b>nothing is sent</b> and the field is left as it was: letting go on a stale draft never sends it.</li>'
             '<li><b>Esc while holding cancels</b>: listening stops, the words of this hold are dropped, nothing is sent, and the field is back to what it held before. Letting go afterwards does nothing.</li>'
             '<li><b>While holding</b> other keys do nothing (so a stray key can&rsquo;t change the text mid-sentence); the chat losing the keyboard cancels, never sends.</li>'
             '<li><b>The setting is one switch</b>, off until chosen, because a key that sends is a change in behaviour.</li></ul></div>')

    # options
    s.append('<h3 class="o"><span class="ol">HOLD A</span>Hold the voice shortcut, &#8984;D<span class="rec">RECOMMENDED</span></h3>')
    s.append('<p class="to">The shortcut people already know: tap &#8984;D to start and stop as now; hold it to talk. <b>Trade-off:</b> no new key to learn or set up, nothing to collide with, and the tap behaviour stays. It is two keys held (the left hand), and the chat has to see the release of D: a key-up event that the build must confirm arrives while &#8984; is down. If it does not, A becomes C below.</p>')
    H = []
    H.append(fig("4A &middot; AT REST", "", footer(mic=micb(), tip="Dictation <span class=\"kb\">&#8984;D</span> &middot; hold to talk"), "Only the tooltip gains words, and only when the switch is on."))
    H.append(fig("4B &middot; HOLDING", "after 0.35 s",
                 footer(field='<span class="tx">Summarize the failing tests in two lines</span><span class="pr"> and name the file</span><span class="cr"></span>',
                        note=note("Listening&nbsp;" + meter() + "&nbsp;&middot; let go to send &middot; <span class=\"kb\">Esc</span> cancels"),
                        mic=micb(on=True), snd=send(words='Release to send'), holding=True),
                 "The mic is lit as for Dictation, the words appear as they do today (the grey tail is still provisional), the note row says what letting go and Esc do, and the Send key shows it will fire. The field gets a lit hairline."))
    H.append(fig("4C &middot; LET GO", "the message goes",
                 footer(note=note("Sent", "g"), mic=micb(), snd=send(), bubble="Summarize the failing tests in two lines and name the file"),
                 "The same send as pressing Return: the bubble appears, the field is empty again, the note says Sent for a moment."))
    H.append(fig("4D &middot; ESC WHILE HOLDING", "cancelled",
                 footer(field='<span class="tx">Draft I had typed before</span>', note=note("Cancelled. Nothing was sent."), mic=micb(), snd=send()),
                 "The words of this hold are gone, the draft that was already there stays, and the note clears itself after two seconds. Letting go now does nothing."))
    H.append(fig("4E &middot; NOTHING HEARD", "let go in silence",
                 footer(field='<span class="tx">Draft I had typed before</span>', note=note("Heard nothing. Nothing was sent."), mic=micb(), snd=send()),
                 "A hold with no words, or a microphone that gave nothing, never sends the draft that was already in the field."))
    s.append('<div class="grid">' + "".join(H) + '</div>')
    s.append('<div class="fig n1" style="margin-top:16px"><div class="t">4F &middot; TAP OR HOLD<span>one key, two meanings</span></div>'
             '<div class="bar"><span class="z"><i class="a">0 to 0.35 s: a tap toggles as today</i><i class="b">from 0.35 s: hold to talk, release sends</i></span></div>'
             '<div class="cp" style="max-width:90ch;margin-top:8px">A press shorter than 0.35 s is a tap and toggles on release as before, so nothing waits. The key&rsquo;s own repeat is ignored (the 0.35 s comes from cl_quick&rsquo;s clock, not from the system&rsquo;s repeat delay).</div></div>')
    s.append('<h3 class="o"><span class="ol">SETTINGS</span>One switch, next to the Dictation row in App</h3>')
    s.append('<p class="to">Hold to talk is about how a key behaves, like the Shortcut and Dictation rows in General &#9656; App, so the switch goes there as a second line of the Dictation row. The Chat page (full at 658 of 666 pt) is not touched by it. The line adds about 35 pt to App, which is still to be measured in the build (the Chat page is the one known to be nearly full). The words say what it does, and the key names follow the shortcut if it is ever changed.</p>')
    sw = gl("Hold to talk", [swt(True) + '<span style="color:#e9e7df">Hold <b>&#8984;D</b> to talk; letting go sends</span>'], "A tap still starts and stops as before. Esc while holding drops what you said.")
    s.append('<div class="grid">' + fig("4G &middot; GENERAL &#9656; APP", "the new row, switch on", app_card(sw), "Off until chosen. With &#8984;D changed to another shortcut the row reads that shortcut.") + '</div>')

    s.append('<h3 class="o"><span class="ol">HOLD B</span>Hold fn / Globe<span class="alt">ALTERNATIVE</span></h3>')
    s.append('<p class="to">One thumb, no chord: hold the Globe key like a walkie-talkie. <b>Trade-off:</b> the nicest key, but macOS owns it. Out of the box a press opens the emoji picker or, twice, starts the system Dictation; for it to be free the person must set &ldquo;Press Globe key to: Do Nothing&rdquo; in System Settings &#9656; Keyboard, which cl_quick can only ask them to do, and many external keyboards have no such key. cl_quick would see the key only while its panel has the keyboard (as for &#8984;D), so no new permission is asked. Not recommended.</p>')
    s.append('<h3 class="o"><span class="ol">HOLD C</span>Hold a key you choose<span class="alt">ALTERNATIVE, AND THE FALLBACK FOR A</span></h3>')
    s.append('<p class="to">A second row, &ldquo;Hold key&rdquo;, with the Shortcut row&rsquo;s recorder: a single modifier such as the right &#8997; or &#8963;, or any key. <b>Trade-off:</b> it can be one key and one hand, and it does not depend on &#8984;D&rsquo;s key-up; the price is a new row to set up, a modifier that other apps may use (the right &#8997; types accents with a letter), and one more thing to explain. The same release, Esc and visual rules apply.</p>')
    sc = gl("Hold to talk", [swt(True) + '<span style="color:#e9e7df">Hold</span>' + pop("Right &#8997;") + '<span style="color:#e9e7df">to talk; letting go sends</span>'], "Record another key with Other&hellip;. A tap on it does nothing.")
    s.append('<div class="grid">' + fig("4H &middot; HOLD C", "the row with its own key", app_card(sc), "") + '</div>')
    s.append('<div class="verdict"><div><span class="h g">RECOMMENDED: HOLD A</span>Hold &#8984;D (tap toggles, hold from 0.35 s talks), release sends only when something new was heard, Esc while holding cancels, the lit mic with a note row while holding, and one switch in General &#9656; App ▸ Dictation, off until chosen. If the build finds that a key-up never arrives with &#8984; down, hold C is the fallback. '
             'Reply <b>hold A</b>, <b>hold B</b> or <b>hold C</b>.</div></div>')
    s.append('</section>')
    return "".join(s)


def page():
    head = ('<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">'
            '<title>cl_quick: four next features</title><style>\n' + base_css + EXTRA_CSS + '</style></head><body>' + symbols + EXTRA_SYMBOLS)
    lede = ('<main class="sk"><h1>cl_quick: four next features</h1>'
            '<p class="lede">Keys for Allow and Deny in &ldquo;Waiting on you&rdquo;, answering a session&rsquo;s question from cl_quick, a fixed language for voice input, and hold-to-talk that sends on release. '
            'Everything is drawn at real size in the 520 pt chat window (the list 500 pt wide) and the 600 pt Settings card, in the app&rsquo;s own look; sample names and folders only. '
            'Nothing is built, nothing is approved. Proposed 2026-12-03.</p>'
            '<div class="nav"><a href="#keys">1 Keys</a><a href="#answer">2 Answer a question</a><a href="#language">3 Voice language</a><a href="#hold">4 Hold to talk</a></div>'
            '<div class="box"><h2>REPLY WITH THESE WORDS</h2><table class="reply tbl"><tr><th>Feature</th><th>Recommended</th><th>Other choices</th></tr>'
            '<tr><td>1 Allow and Deny keys</td><td><span class="w">keys A</span> chords on an opened request, a hold for warned ones</td><td><span class="w n">keys B</span> arm, then confirm &middot; <span class="w n">keys C</span> single letters (not recommended)</td></tr>'
            '<tr><td>2 Answer a question</td><td><span class="w">answer A</span> a form in the opened row, then Send (feasible, tried live)</td><td><span class="w n">answer B</span> option keys on the row &middot; <span class="w n">answer C</span> no answering: Open and Copy question</td></tr>'
            '<tr><td>3 Voice language</td><td><span class="w">language A</span> one pop-up with both engines&rsquo; languages, <span class="w">where A</span> on the engine line</td><td><span class="w n">language B</span> only languages cl_quick can fix &middot; <span class="w n">language C</span> A plus a switch on the mic &middot; <span class="w n">where B</span> a second line, shorter Instructions box</td></tr>'
            '<tr><td>4 Hold to talk</td><td><span class="w">hold A</span> hold &#8984;D</td><td><span class="w n">hold B</span> hold fn/Globe (not recommended) &middot; <span class="w n">hold C</span> a key you choose</td></tr>'
            '<tr><td>All at once</td><td><span class="w">all recommended</span></td><td></td></tr></table></div>')
    return head + lede + section_keys() + section_answer() + section_language() + section_hold() + '</main></body></html>\n'


if __name__ == "__main__":
    open(OUT, "w").write(page())
    print("wrote", os.path.relpath(OUT), os.path.getsize(OUT), "bytes")
