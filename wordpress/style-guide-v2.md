# Style Guide: "It's All Digital To Me" (itsalldigitaltome.com)
## Version 2 — Earth-Toned Academic

Use this as a reference when generating HTML pages, WordPress content, SVG diagrams, or any web assets for this site. Paste this entire file into any Claude conversation as context.

---

## Brand Identity

- **Site Name:** It's All Digital To Me
- **Tagline:** Trying to make sense of digital design.
- **URL:** www.itsalldigitaltome.com
- **Author:** Kyle Gilsdorf (Kyle.Gilsdorf@ASU.EDU)
- **Tone:** Academic but approachable. Technical content presented with the rigor of a textbook and the warmth of handwritten notes.
- **Logo:** Geometric overlapping triangles (thin strokes, no fill) with a small circle, rendered in muted stone/taupe tones on black. SVG recreation below.

---

## Color Palette — Earth Tones

### Core Colors
| Token        | Hex       | Usage                                          |
|--------------|-----------|-------------------------------------------------|
| `--bg`       | `#f4efe7` | Page background (parchment)                     |
| `--surface`  | `#faf7f2` | Cards, callouts, definition boxes, table bg     |
| `--s2`       | `#ebe5da` | Alt backgrounds, table headers, figure captions |
| `--s3`       | `#ddd5c8` | Tertiary surface, equation row borders          |
| `--bdr`      | `#c4b8a6` | Borders, figure frames, table rules             |
| `--bdr-dark` | `#a89a85` | Double-rule dividers, footer border             |
| `--black`    | `#1a1610` | Site header background                          |
| `--txt`      | `#332a20` | Primary body text (espresso)                    |
| `--dim`      | `#6e6354` | Secondary text, captions, figure descriptions   |
| `--mute`     | `#978a7a` | Tertiary text, equation numbers, footnotes      |

### Accent Colors
| Token    | Hex       | Nickname      | Usage                                        |
|----------|-----------|---------------|----------------------------------------------|
| `--blue` | `#3d6b7f` | Slate teal    | Clock signals, links, DFF outlines (launch)  |
| `--grn`  | `#4a7a52` | Sage green    | Data paths, combinational logic, valid states |
| `--org`  | `#9e4a3a` | Terracotta    | Violations, warnings, section numbers, defs  |
| `--purp` | `#6b5278` | Dusty plum    | Labels, annotations, placeholders            |
| `--yel`  | `#8c7234` | Sienna/gold   | Formulas, timing values, delay annotations   |

### Diagram-Specific
| Token           | Hex       | Usage                         |
|-----------------|-----------|-------------------------------|
| `--fbg`         | `#f0ebe2` | Diagram/figure background     |
| `--diagram-grid`| `#ddd5c8` | SVG background grid lines     |

---

## Typography

| Element                | Font Family                                              | Size    | Weight | Notes                                    |
|------------------------|----------------------------------------------------------|---------|--------|------------------------------------------|
| **Body text**          | `'EB Garamond', 'Times New Roman', Georgia, serif`       | 13pt    | 400    | Line-height: 1.9, justified, hyphens:auto|
| **Site title (header)**| `'Cormorant Garamond', serif`                            | ~2rem   | 300    | Uppercase, letter-spacing .28em          |
| **Page title**         | `'Cormorant Garamond', serif`                            | ~2.6rem | 500    | Italic                                   |
| **Section headings**   | `'Cormorant Garamond', serif`                            | 1.35rem | 600    | Small-caps, letter-spacing .04em         |
| **Section numbers**    | `'Cormorant Garamond', serif`                            | 1.6rem  | 700    | Roman numerals (I, II, III...), terracotta|
| **Subsection (h3)**    | `'Cormorant Garamond', serif`                            | 1.15rem | 600    | Italic                                   |
| **Sub-subsection (h4)**| `'EB Garamond', serif`                                   | 1rem    | 600    | Italic, color: --dim                     |
| **Tagline**            | `'Montserrat', sans-serif`                               | 8px     | 400    | Uppercase, letter-spacing .35em          |
| **Diagrams (SVG)**     | `'Courier New', Courier, monospace`                      | 10-11px | 600-700| All text inside SVG diagrams             |
| **Code blocks (SDC)**  | `'Courier New', Courier, monospace`                      | 9.5pt   | 400    | Sienna/gold color                        |
| **Tags / chips**       | `'Courier New', Courier, monospace`                      | 8-9px   | 600-700| Uppercase, wide letter-spacing           |
| **Nav section labels** | `'Courier New', Courier, monospace`                      | 8-9px   | 700    | Uppercase, letter-spacing .14em          |
| **Drop caps**          | `'Cormorant Garamond', serif`                            | 3.2em   | 600    | First letter of first paragraph per section |
| **Equation numbers**   | `'EB Garamond', serif`                                   | 10pt    | 400    | Right-aligned, muted taupe color         |
| **Figure numbers**     | `'EB Garamond', serif`                                   | 10pt    | 700    | "Figure N." bold, normal (not italic)    |
| **Definition labels**  | `'Cormorant Garamond', serif`                            | 11pt    | 700    | Small-caps, terracotta                   |

### Google Fonts Import
```css
@import url('https://fonts.googleapis.com/css2?family=Cormorant+Garamond:ital,wght@0,300;0,400;0,500;0,600;0,700;1,300;1,400;1,500&family=EB+Garamond:ital,wght@0,400;0,500;0,600;0,700;1,400;1,500&family=Montserrat:wght@300;400;600;700&display=swap');
```

### KaTeX
Equations are rendered via KaTeX (CDN). Include these in `<head>`:
```html
<link rel="stylesheet" href="https://cdn.jsdelivr.net/npm/katex@0.16.9/dist/katex.min.css">
<script defer src="https://cdn.jsdelivr.net/npm/katex@0.16.9/dist/katex.min.js"></script>
<script defer src="https://cdn.jsdelivr.net/npm/katex@0.16.9/dist/contrib/auto-render.min.js"
  onload="renderMathInElement(document.body,{delimiters:[
    {left:'$$',right:'$$',display:true},
    {left:'$',right:'$',display:false}
  ]});"></script>
```
- Display math: `$$..$$`
- Inline math: `$..$`

---

## CSS Variables (copy-paste ready)

```css
:root {
  --bg: #f4efe7;
  --surface: #faf7f2;
  --s2: #ebe5da;
  --s3: #ddd5c8;
  --bdr: #c4b8a6;
  --bdr-dark: #a89a85;
  --black: #1a1610;
  --txt: #332a20;
  --dim: #6e6354;
  --mute: #978a7a;
  --blue: #3d6b7f;
  --grn: #4a7a52;
  --org: #9e4a3a;
  --purp: #6b5278;
  --yel: #8c7234;
  --fbg: #f0ebe2;
}
```

---

## Layout & Components

### Site Header
- Background: `--black` (#1a1610)
- Logo: SVG geometric triangles, strokes in #d0c8bc / #b0a898 / #908878
- Title: Cormorant Garamond 300, uppercase, letter-spacing .28em, color #e8e2d8
- Tagline: Montserrat 8px, uppercase, letter-spacing .35em, color #7a7264

### Page Title
- Cormorant Garamond 500, italic
- Subtitle: EB Garamond 12pt italic, color --dim
- Chips: Courier New 8px, 2px border-radius, 1px border

### Section Headers
- Roman numeral: Cormorant Garamond 1.6rem 700, terracotta (#9e4a3a)
- Title: Cormorant Garamond 1.35rem 600, small-caps
- Underline: double 3px rule in --bdr-dark (#a89a85)

### Drop Caps
Applied to the first `<p>` inside each `.section`:
```css
.section > p:first-of-type::first-letter {
  font-family: 'Cormorant Garamond', serif;
  float: left;
  font-size: 3.2em;
  line-height: .78;
  font-weight: 600;
  padding: 0 8px 0 0;
  color: var(--txt);
}
```

### Definition Boxes
For key terms (setup time, clock skew, CRPR, etc.):
```html
<div class="definition">
  <div class="def-label">Definition — Term Name</div>
  Description text here...
</div>
```
- Left border: 3px solid terracotta (#9e4a3a)
- Background: --surface
- Label: Cormorant Garamond 700, small-caps, terracotta

### Numbered Figures
Every diagram gets a sequential figure number:
```html
<figure class="fig">
  <div class="fig-inner">[SVG diagram]</div>
  <figcaption><span class="fig-num">Figure 1.</span> Caption text here.</figcaption>
</figure>
```
- Container: 1px border --bdr, bg --fbg, border-radius 4px
- Caption bar: bg --s2, border-top 1px --bdr, italic, 10pt
- Figure number: bold, not italic, --txt color

### Numbered Equations
Journal-style equation numbering, right-aligned:
```html
<div class="eq">
  <span class="eq-body">$$LaTeX here$$</span>
  <span class="eq-num">(1)</span>
</div>
```
- Row: bg --surface, top/bottom border 1px --s3
- Number: 10pt, --mute color, right-aligned

### Ornamental Section Dividers
Instead of plain `<hr>`, use:
```html
<hr class="ornament">
```
Renders as a centered § pilcrow in EB Garamond, --bdr-dark color.

### Callout Boxes
```html
<div class="callout" data-label="Label Text">Content</div>
```
- Background: --surface
- Border: 1px solid --bdr, border-radius 4px
- Label: absolute positioned badge, Courier New 8px uppercase
- Variants:
  - Default: --txt background badge
  - `.warn`: terracotta (#9e4a3a) border and badge
  - `.ok`: sage (#4a7a52) border and badge
  - `.info`: dusty plum (#6b5278) border and badge

### Placeholder Boxes (for incomplete research)
```html
<div class="placeholder">
  <div class="ph-icon">✎</div>
  <div class="ph-title">Topic Title</div>
  <div class="ph-notes">Research notes and guidance here.</div>
</div>
```
- Border: 1.5px dashed dusty plum (#6b5278)
- Background: #f5f0f8 (faint lavender)
- Icon badge: plum bg, white text
- Title: Cormorant Garamond italic, plum

### Code Blocks (SDC, Verilog)
```html
<div class="code">SDC commands here</div>
```
- Background: --surface
- Border: 1px solid --bdr
- Font: Courier New 9.5pt
- Color: sienna/gold (#8c7234)
- White-space: pre, overflow-x: auto

### Tables
- Header row: bg --s2, small-caps, letter-spacing .04em, border-bottom 2px --bdr-dark
- Cells: 7-8px padding, border-bottom 1px --bdr
- Hover: bg --s2
- Font: EB Garamond 11pt

### Tags
```html
<span class="tag">reg2reg</span>
```
- Courier New 9px bold, bg --s2, 1px border --bdr, border-radius 2px

### Footer
- Three-column: Location / Hours / Contact
- Headings: Cormorant Garamond 600 italic 12px
- Body: 11px --dim
- Copyright: Courier New 9px, --mute, letter-spacing .06em
- Top border: double 3px --bdr-dark (matches section headers)

---

## SVG Diagram System

All diagrams use Courier New and the earth-toned palette. Every SVG has a subtle grid background.

### SVG Template
```xml
<svg viewBox="0 0 [W] [H]" xmlns="http://www.w3.org/2000/svg"
     style="font-family:'Courier New',Courier,monospace">
  <defs>
    <pattern id="g" width="20" height="20" patternUnits="userSpaceOnUse">
      <path d="M 20 0 L 0 0 0 20" fill="none" stroke="#ddd5c8" stroke-width=".3"/>
    </pattern>
    <pattern id="hatch" width="6" height="6" patternUnits="userSpaceOnUse"
             patternTransform="rotate(45)">
      <line x1="0" y1="0" x2="0" y2="6" stroke="#9e4a3a" stroke-width="1.5" opacity=".35"/>
    </pattern>
  </defs>
  <rect width="[W]" height="[H]" fill="url(#g)" rx="4" stroke="#c4b8a6" stroke-width=".5"/>

  <!-- Content here. Color reference:
       Clock/control:  #3d6b7f (slate teal)
       Data paths:     #4a7a52 (sage green)
       Violations:     #9e4a3a (terracotta)
       Labels:         #6b5278 (dusty plum)
       Annotations:    #8c7234 (sienna gold)
       Primary text:   #332a20 (espresso)
       Secondary text: #6e6354 (warm gray)
       Muted text:     #978a7a (taupe)
       Box fill:       #faf7f2 (warm white)
       Box stroke:     #c4b8a6 (stone border)
       Label box fill: #f5efe2 (tinted cream)
       Hatch fill:     url(#hatch) for violation zones
  -->
</svg>
```

### DFF Component
```xml
<rect x="[x]" y="[y]" width="60" height="50" rx="4" fill="#faf7f2" stroke="#3d6b7f" stroke-width="1"/>
<text x="[x+8]" y="[y+20]" fill="#3d6b7f" font-size="11" font-weight="700">D</text>
<text x="[x+42]" y="[y+20]" fill="#3d6b7f" font-size="11" font-weight="700">Q</text>
<polyline points="[x+24],[y+46] [x+30],[y+38] [x+36],[y+46]" fill="none" stroke="#3d6b7f" stroke-width="1"/>
```

### Combinational Logic Cloud
```xml
<ellipse cx="[cx]" cy="[cy]" rx="50" ry="20" fill="#faf7f2" stroke="#4a7a52"
         stroke-width="1" stroke-dasharray="4,2"/>
<text x="[cx]" y="[cy+4]" fill="#4a7a52" font-size="10" font-weight="700"
      text-anchor="middle">COMB</text>
```

### Annotation Box
```xml
<rect x="[x]" y="[y]" width="[w]" height="[h]" rx="4" fill="#f5efe2" stroke="#c4b8a6" stroke-width="1"/>
<text x="[center]" y="[middle]" fill="#8c7234" font-size="11" font-weight="700"
      text-anchor="middle">[text]</text>
```

### Waveform Colors
- Clock waveform: #3d6b7f, stroke-width 1.5-1.8
- Data waveform: #4a7a52, stroke-width 1.5-1.8
- Output waveform: #9e4a3a, stroke-width 1.5-1.8
- Timing measurement arrows: #8c7234, stroke-width 2-2.5
- Dashed reference lines: any accent color, stroke-dasharray="4,3", stroke-width 0.5-0.8

---

## Logo SVG

```xml
<svg viewBox="0 0 100 100" xmlns="http://www.w3.org/2000/svg">
  <polygon points="50,8 92,78 8,78" fill="none" stroke="#d0c8bc" stroke-width="1"/>
  <polygon points="50,22 78,72 22,72" fill="none" stroke="#b0a898" stroke-width=".7"
           transform="rotate(15,50,55)"/>
  <polygon points="50,30 70,68 30,68" fill="none" stroke="#908878" stroke-width=".5"
           transform="rotate(-10,50,55)"/>
  <circle cx="50" cy="52" r="12" fill="none" stroke="#c0b8ac" stroke-width=".5"/>
</svg>
```

---

## Academic Formatting Checklist

When generating pages for this site, apply:

- [ ] EB Garamond 13pt justified body text with hyphens
- [ ] Cormorant Garamond for headings, section numbers, definitions
- [ ] Courier New for all diagrams, code, tags, chips
- [ ] Roman numeral section numbers (I, II, III...) in terracotta
- [ ] Double-rule borders under section heads and at footer
- [ ] Small-caps for section titles and table headers
- [ ] Drop caps on first paragraph of each section
- [ ] Definition boxes for key terms (terracotta left border)
- [ ] Numbered figures ("Figure N.") with italic captions in tinted bar
- [ ] Numbered equations (right-aligned) in bordered rows
- [ ] Ornamental § dividers between subsections
- [ ] KaTeX for all math (display $$ and inline $)
- [ ] Justified text with hyphenation
- [ ] Earth-toned SVG diagrams with Courier New and grid background
- [ ] Placeholder boxes (dashed plum border) for incomplete research
- [ ] Site header (black) and footer (Location/Hours/Contact) matching brand
