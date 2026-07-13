#  Brick Breaker 
### 8086 Assembly Language | VGA Mode 13h | MASM + DOSBox

> Built as part of **EE-2003: Computer Organization and Assembly Language**  
> FAST-NUCES | BS Software Engineering | Spring 2026

---


##  About

A fully functional Brick Breaker arcade game written entirely in **8086 Assembly Language** — no game engine, no graphics library, no shortcuts. Every pixel is written directly to video memory at segment `A000h`. Every sound is generated through direct port programming. Every collision is resolved using pure coordinate math.

The project was developed across **3 iterations** covering UI prototyping, full game logic, and advanced features including multi-level progression, a power-up system, PC speaker sounds, mouse support, file I/O, and visual effects.

---

##  Gameplay

- Control a **paddle** at the bottom of the screen using arrow keys or the mouse
- A **ball** bounces around breaking bricks arranged in a grid
- Catch falling **power-ups** for temporary effects
- Clear all bricks across **3 levels** to win
- Miss the ball → lose a life. Lose all 3 → Game Over

---

##  Screens

```
Program Start
    │
    ▼
[ Splash Screen ] ──── any key ────► [ Name Input ] ──── ENTER ────► [ Main Menu ]
                                                                            │
                        ┌───────────────────────────────────────────────────┤
                        │              │              │              │
                   Start Game    Instructions    High Scores       Exit
                        │
                   [ Level 1 ] ──► [ Level 2 ] ──► [ Level 3 ]
                        │                                │
                   lives = 0                     all bricks cleared
                        │                                │
                  [ Game Over ]                   [ Win Screen ]
                        │                                │
                        └──────────► [ Main Menu ] ◄─────┘
```

---

##  Features

### 3 Distinct Levels

| Level | Layout | Ball Speed | Frame Delay | Brick Colours |
|-------|--------|-----------|-------------|---------------|
| 1 | Full 7×10 grid | 1 px/frame | 12,000 | Red / Green / Blue |
| 2 | Checkerboard pattern | 1 px/frame | 10,000 | Yellow / Magenta / Orange |
| 3 | Fortress pattern | 2 px/frame | 8,000 | White / Cyan / Light Red |

###  Power-Up System

| Type | Colour | Effect | Duration |
|------|--------|--------|----------|
| Slow Ball | Cyan | Reduces ball speed to 1 | 800 frames |
| Fast Ball | Red | Increases ball speed by 2 | 600 frames |
| Extra Life | Green | +1 life (max 3) | Permanent |
| Wide Paddle | Yellow | Paddle width +24px | 700 frames |

- Spawned **probabilistically** (≈1-in-8 bricks) using an LCG seeded from the BIOS timer
- Only one power-up active on screen at a time
- Timed effects restore original state automatically on expiry or life loss

###  PC Speaker Sounds
8 distinct sounds via direct **port 61h** and **8253 timer** programming:
- Wall bounce, brick break, paddle hit, life lost, ball launch, power-up collect, level complete, game over

###  Mouse Support
Paddle position controlled via **INT 33h** mouse driver alongside Left/Right arrow keys.

###  File I/O
High scores saved to and loaded from `SCORES.DAT` using **INT 21h** DOS file services. Persists across sessions.

###  Visual Effects
- **Ball trail** — 4-slot ring buffer of fading ghost positions
- **Brick break flash** — 2-frame white flash at destroyed brick location
- **Paddle rainbow glow** — 8-colour shimmer for 5 frames after each bounce
- **Danger zone** — red line flashes at bottom when ball enters critical zone
- **Score flash**, **heart pulse**, **HUD colour cycling**
- **Power-up spin** — falling sprite border cycles through 4 colours

###  Pause System
Press **P** to pause — ball and power-ups freeze, a `PAUSED` banner appears. Press **P** again to resume.

---

##  Technical Design

### Architecture
```
.MODEL SMALL
.STACK 4096
.DATA   → all game variables (ball, paddle, bricks, power-ups, scores)
.CODE   → all procedures
```

### Graphics
- **VGA Mode 13h** — 320×200 pixels, 256 colours
- Direct writes to `ES:DI` at segment `A000h` using `REP STOSB`
- No INT 10h `AH=0Ch` — direct memory writes only for performance

### Collision Detection
- **Walls** — coordinate comparison with clamp
- **Paddle** — rect-vs-rect: `ballX+4 > paddleX AND ballX < paddleX+paddleW`
- **Bricks** — scans all 70 entries; first hit reverses `ballDY` and exits loop (prevents double-negation)
- **Power-up** — rect-vs-rect against paddle every frame

### Game Loop Order (per frame)
```
1. Tick all visual effect timers
2. Poll mouse (INT 33h)
3. Update random seed (XOR BIOS tick)
4. Non-blocking keyboard check (INT 16h AH=01h)
5. Move falling power-up
6. Erase ball trail ghosts
7. Update ball X → wall collision
8. Update ball Y → paddle hit or life loss
9. Check brick collisions
10. Draw trail + ball
11. Check level complete
12. Apply frame delay
```

### Key Interrupts Used

| Interrupt | Function |
|-----------|----------|
| `INT 10h AH=00h` | Set video mode (13h / 03h) |
| `INT 16h AH=01h` | Non-blocking keyboard check |
| `INT 16h AH=00h` | Blocking keyboard read |
| `INT 21h AH=3Ch/3Dh/3Fh/40h/3Eh` | File create / open / read / write / close |
| `INT 21h AH=4Ch` | Terminate program |
| `INT 1Ah AH=00h` | BIOS timer tick (random seed) |
| `INT 33h AX=0000h` | Mouse driver init |
| `INT 33h AX=0003h` | Read mouse position |

---

##  Repository Structure

```
/
├── a102.asm          ← Full game source (single file, ~7300 lines)
├── SCORES.DAT        ← Auto-generated on first run (high scores)
└── README.md
```

---

##  How to Run

### Requirements
- [MASM 6.x](https://www.masm32.com/) (Microsoft Macro Assembler)
- [DOSBox](https://www.dosbox.com/)

### Steps

```bash
# 1. Mount your project folder in DOSBox
mount C path\to\project\folder
C:

# 2. Assemble
ml /c /Zi a102.asm

# 3. Link
link a102.obj

# 4. Run
a102.exe
```

> **Tip:** Set DOSBox cycles to around `3000` for best gameplay speed. Too high and Level 3 becomes extremely fast.

---

## 🎮 Controls

| Key | Action |
|-----|--------|
| `←` / `→` Arrow | Move paddle |
| `A` / `D` | Move paddle (alternate) |
| `P` | Pause / Resume |
| `ESC` | Return to Main Menu |
| Mouse | Move paddle (if driver available) |

---

## 📊 Project Marks

| Iteration | Focus | Marks |
|-----------|-------|-------|
| Iteration 1 | Graphics & UI Prototype | 30 / 30 |
| Iteration 2 | Functional Game — Level 1 | 40 / 40 |
| Iteration 3 | Full Game + Advanced Features | 30 / 30 |
| Bonus Features | File I/O, Pause, Sound, Mouse, Effects | +10 / +10 |
| **Total** | | **110 / 100** |

---

## ⚠️ Known Limitations

- Level 1 and Level 2 share ball speed (1 px/frame); speed increase happens at Level 3
- Extra Life capped at 3 lives (design choice for difficulty balance)
- `SCORES.DAT` must be in the active DOSBox mounted directory
- Tuned for ~3000 DOSBox cycles; very high cycle counts may make Level 3 unplayably fast

---

*EE-2003: Computer Organization and Assembly Language | FAST-NUCES BS-SE | Spring 2026*
