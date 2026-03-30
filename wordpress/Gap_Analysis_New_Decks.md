# Gap Analysis: New Source Materials
## Data_Types_(Presentation).pptx · DPI.pptx · 04_03_DPI.pptx · SystemVerilog.docx

---

## Overview

These four files introduce **two major topics** not yet represented as standalone pages on the site, plus supplementary depth for one existing page:

| Source | Slides/Pages | Primary Target |
|--------|-------------|----------------|
| Data_Types_(Presentation).pptx | 26 slides | **NEW PAGE: SV_Data_Types.html** |
| SystemVerilog.docx | ~95 pages | **NEW PAGE: SV_Data_Types.html** + multiple existing pages |
| DPI.pptx | 20 slides | Existing: SV_DPI.html |
| 04_03_DPI.pptx | 21 slides | Existing: SV_DPI.html |

The Site Audit already flags **Data Types & Structures** as a HIGH-priority missing page. These decks and the docx provide the source material to build it.

---

## SOURCE 1: Data_Types_(Presentation).pptx — 26 slides

### Maps to: **NEW PAGE — SV_Data_Types.html** (does not exist yet)

| Slide | Topic | Site Status | Notes |
|-------|-------|-------------|-------|
| 1 | Title / overview | — | Course metadata |
| 2 | Table of contents: 4-state, 2-state, arrays, packages, user-defined types, casting, strings | — | Defines page structure |
| 3 | What is SystemVerilog? HDVL, superset of Verilog, feature summary | ❌ **MISSING** | Brief intro needed on any SV page |
| 4 | SV as extension of Verilog (diagram) | ❌ **MISSING** | Visual: Verilog → SV feature expansion |
| 5 | New data type summary: logic (4-state), bit/byte/int/shortint/longint (2-state), typedef, enum, package | ❌ **MISSING** | Core reference table — the backbone of the page |
| 6 | void, null, string types | ❌ **MISSING** | |
| 7 | `logic` type — traffic FSM example showing logic replacing reg in combinational code | ❌ **MISSING** | Key example: logic in always @* |
| 8 | `logic` — can be driven by assign, gate, and module (unlike reg) | ❌ **MISSING** | Shows continuous assign + gate + module all driving logic |
| 9 | `bit` — 2-state, X/Z silently converted. Warning about connecting to DUT outputs | ❌ **MISSING** | Critical warning about 2-state lossy conversion |
| 10 | `byte` — signed 8-bit, wraps from 127→−128 | ❌ **MISSING** | Counter example showing overflow |
| 11 | `shortint`, `int`, `longint` — widths and signedness | ❌ **MISSING** | Code example with $monitor |
| 12 | `var` keyword — documents variable intent, default logic if no explicit type | ❌ **MISSING** | |
| 13 | `typedef` — user-defined types, simpler names | ❌ **MISSING** | |
| 14 | `enum` — named values, base type, synthesizable methods (.first, .last, .next, .prev, .num) | ❌ **MISSING** | |
| 15 | `struct` — packed vs unpacked, postfix naming convention (_s) | ❌ **MISSING** | |
| 16 | `union` — simple, packed, tagged. Three types explained | ❌ **MISSING** | |
| 17 | `package` — declaration space, import syntax (explicit, wildcard) | ❌ **MISSING** | |
| 18 | `type` operator — parameterized DFF with type parameter, casting operator (') | ❌ **MISSING** | Elegant example: DFF #(.data_t(logic [7:0])) |
| 19 | Constants — `const` vs `localparam`, const class instances | ❌ **MISSING** | |
| 20 | Rules: Verilog reg/wire strictness vs SV logic simplification, static vs automatic | ❌ **MISSING** | Comparison table |
| 21 | Design language comparison: synthesis support, .* connectivity, dynamic memory (queues) | ❌ **MISSING** | |
| 22 | Fixed-size unpacked multi-dimensional arrays — visualization diagram | ❌ **MISSING** | 4D array visual |
| 23 | Packed/unpacked array access — indexing rules, byte copy example | ❌ **MISSING** | joe[9] = joe[8] + 1 example |
| 24 | `foreach` — iterating multi-dimensional arrays, dimension skipping | ❌ **MISSING** | Three examples with different dimension patterns |
| 25 | Packed array access — 32'hCafe_Dada byte selection example | ❌ **MISSING** | Visual: bit-level indexing |
| 26 | Packed multi-dimensional array visualization | ❌ **MISSING** | Contrast with slide 22 unpacked version |

**Every slide is new content.** None of this exists on any current page.

---

## SOURCE 2: SystemVerilog.docx — ~95 pages

### Maps to: **Multiple pages** (Data Types page + supplements for existing pages)

This is a comprehensive SystemVerilog reference document. The content maps as follows:

#### For NEW PAGE — SV_Data_Types.html:

| Section | Topic | Notes |
|---------|-------|-------|
| 1.1 Singular Datatypes | bit, byte, var, ref, logic, integers, floating point, void/null, enum, typedef, strings | Matches and extends Data Types deck slides 5–19 |
| 1.1.12 Arrays | Fixed-size, dynamic, queues, associative arrays | Extensive coverage with code examples |
| 1.1.13 Type Casting | $cast, static casting, '<data_type> syntax | Not in the deck |
| 1.2 Aggregate Datatypes | struct (packed/unpacked), union (packed/tagged/unpacked) | Extends deck slides 15–16 significantly |
| 1.4 Interfaces | interface, modport | **Also flagged as HIGH priority missing page in Site Audit** |
| 1.14 Packages | package, import, export | Extends deck slide 17 |

#### For EXISTING pages — supplementary content:

| Docx Section | Maps To | What It Adds |
|--------------|---------|-------------|
| 1.3 Modules, Programs | SV_Programs.html | Brief but confirms program vs module distinction |
| 1.5 Process Block | Sequential_Elements.html | always_comb, always_ff, always_latch — already placeholdered |
| 1.5.1 Clocking | SV_Programs.html | Clocking blocks — already mentioned in Patch 6 placeholder |
| 1.6 Procedural Statements | Behavioral_Modeling.html | if/else, case, loops — already covered |
| 1.7 Methods (Tasks/Functions) | **NEW PAGE needed** | Site Audit flags Tasks & Functions as MEDIUM priority |
| 1.7.3 Variable Scope (automatic) | SV_Automatic.html | Confirms existing content, adds depth |
| 1.8 Printing | General utility | $display, $write, $sformat — could go in any page |
| 1.9 Events | SV_Events.html | Confirms existing content |
| 1.10 Mailboxes | SV_Mailboxes.html | Extensive: parameterized mailboxes, try_get, memory semantics — fills existing placeholders |
| 1.11 Semaphores | SV_Semaphores.html | Confirms existing content |
| 1.12 Processes | Sequential_Elements.html | always_comb, always_ff, always_latch with code examples |
| 1.13 Threads | SV_Threads.html | fork/join, process class — fills existing placeholders |
| 1.15 Macros | **No page exists** | `define, `ifdef, `include — could be standalone or part of Data Types |
| 1.16 Classes | **NEW PAGE needed** | Site Audit flags Classes & OOP as HIGH priority |
| 1.17 Randomization | SV_Constrained_Random.html | rand_mode, pre/post_randomize, constraints — mostly covered |
| 1.18 Assertions | **NEW PAGE needed** | Site Audit flags Assertions (SVA) as HIGH priority. 40+ pages of content |
| 1.19 Coverage | **NEW PAGE needed** | Site Audit flags Functional Coverage as HIGH priority |

---

## SOURCE 3: DPI.pptx — 20 slides

### Maps to: Existing SV_DPI.html

| Slide | Topic | Status | Notes |
|-------|-------|--------|-------|
| 1 | Topics overview | ✅ | — |
| 2 | Why DPI? Reuse C/C++ models | ✅ | Section I |
| 3 | PLI background (IEEE 1364-1995) | ✅ | Section II |
| 4 | VPI background (IEEE 1364-2001) | ✅ | Section II |
| 5 | DPI overview (IEEE 1800-2005/2009) | ✅ | Section III |
| 6 | PLI/VPI interface functions required | ✅ | Section II |
| 7 | PLI example: C model + PLI_calltf | ⚠️ PLACEHOLDER | PLI/VPI Interface Functions Detail placeholder exists |
| 8 | PLI example: PLI_checktf, veriusertfs[] | ⚠️ PLACEHOLDER | Same placeholder |
| 9 | PLI example: Verilog module using $mux2_1 | ⚠️ PLACEHOLDER | Complete PLI Version placeholder exists |
| 10 | PLI vs DPI comparison | ✅ | Section V |
| 11 | DPI example: same C model, import declaration | ✅ | Section V |
| 12 | DPI layers diagram | ✅ | Section III |
| 13 | Import and Export definitions | ✅ | Section IV |
| 14 | Tasks & Functions: imported/exported types | ✅ | Section VI |
| 15 | Imported task example with export | ✅ | Section VI |
| 16 | DPI namespace: renaming with = syntax | ✅ | Section IV |
| 17 | pure vs context qualifiers | ✅ | Section VII |
| 18 | SV tasks/functions called from C | ⚠️ PLACEHOLDER | "Calling SV Tasks/Functions from C" placeholder exists |
| 19 | Passing types: packed array conversion | ✅ | Section VIII |
| 20 | Passing arguments: output/input direction | ✅ | Section VIII |

**No new gaps.** All missing content already has placeholders. This deck confirms and can be used to fill those existing placeholders.

---

## SOURCE 4: 04_03_DPI.pptx — 21 slides

### Maps to: Existing SV_DPI.html

This is a near-duplicate of DPI.pptx (same instructor, same examples, slightly different slide ordering). Slide-by-slide comparison:

| 04_03 Slide | Matches DPI.pptx Slide | Differences |
|-------------|----------------------|-------------|
| 1 | — | Full course overview (Day 4 context) |
| 2 | — | Title slide |
| 3–6 | 2–5 | Identical content |
| 7 | 6 | Identical PLI/VPI interface diagram |
| 8–10 | 7–9 | Identical PLI code examples |
| 11 | 10 | Identical PLI vs DPI comparison |
| 12 | 11 | Identical DPI example |
| 13 | 12 | Identical DPI layers |
| 14 | 13 | Identical import/export |
| 15 | 14 | Identical tasks & functions |
| 16 | 15 | Identical imported task |
| 17 | 16 | Identical namespace |
| 18 | 17 | Identical pure/context |
| 19 | 18 | Identical SV from C |
| 20 | 19 | Identical passing types |
| 21 | 20 | Identical passing arguments |

**No new content beyond DPI.pptx.** This is the same lecture given in a different semester. Can be safely treated as a duplicate.

---

## SUMMARY: What's Genuinely NEW

### 1. NEW PAGE NEEDED: SV_Data_Types.html (HIGH priority)

This is the single largest gap on the entire site. Between the 26-slide deck and the ~40 pages of docx coverage (sections 1.1–1.2, 1.14), there is enough source material for a comprehensive page covering:

- **Section I**: Why New Data Types? (SV as Verilog superset)
- **Section II**: 4-State Types — `logic` replacing reg/wire
- **Section III**: 2-State Types — `bit`, `byte`, `shortint`, `int`, `longint` (with X/Z conversion warning)
- **Section IV**: Special Types — `void`, `null`, `string`, `real`, `shortreal`
- **Section V**: User-Defined Types — `typedef`, `enum` (with methods), `const`
- **Section VI**: Aggregate Types — `struct` (packed/unpacked), `union` (packed/tagged)
- **Section VII**: Arrays — fixed-size, dynamic, queues, associative (with visualizations)
- **Section VIII**: Packed vs Unpacked — dimension rules, foreach, indexing
- **Section IX**: Type Casting — `$cast`, static casting, `'(type)`
- **Section X**: Packages — `package`, `import`, scope resolution
- **Section XI**: The `var` Keyword & Type Operator
- **Section XII**: Design Rules — Verilog vs SV comparison table

### 2. Docx Provides Fill Material for Existing Placeholders

The docx sections on mailboxes (1.10), threads (1.13), processes (1.12), and randomization (1.17) contain code examples and explanations that can directly fill existing placeholders on their respective pages.

### 3. Four More HIGH-Priority Pages Identified (No Decks Yet)

The docx has substantial content for pages the Site Audit flags as missing, but for which no dedicated lecture decks have been provided:

| Missing Page | Docx Coverage | Estimated Content |
|-------------|---------------|-------------------|
| **SV_Classes_OOP.html** | Sections 1.16.1–1.16.6 | ~30 pages: basics, encapsulation, inheritance, polymorphism, parameterized classes |
| **SV_Assertions.html** | Sections 1.18.1–1.18.19 | ~40 pages: immediate/concurrent assertions, properties, sequences, delay/repetition operators |
| **SV_Coverage.html** | Sections 1.19.1–1.19.5 | ~15 pages: covergroups, coverpoints, bins, cross coverage |
| **SV_Interfaces.html** | Section 1.4 | ~5 pages: interface, modport (brief in docx, may need more sources) |

### 4. No New Gaps for SV_DPI.html

Both DPI decks (DPI.pptx and 04_03_DPI.pptx) are near-duplicates covering the same material already on the page. All missing content is already placeholdered. The "Compilation, Linking, and Data Type Mapping" placeholder we just added (Patch 13) covers the main practical gap.

---

## RECOMMENDED NEXT STEPS

1. **Build SV_Data_Types.html** — highest-impact new page; source material is ready
2. **Fill existing placeholders** on SV_Mailboxes, SV_Threads, SV_Semaphores using docx code examples
3. **Build SV_Classes_OOP.html** when ready — docx section 1.16 provides 30+ pages
4. **Build SV_Assertions.html** when ready — docx section 1.18 provides 40+ pages
5. **Build SV_Coverage.html** when ready — docx section 1.19 provides 15+ pages
