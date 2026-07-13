;============================================================
;  BRICK BREAKER - ENHANCED EDITION
;  MASM 8086 | .MODEL SMALL | DOSBox
;  INT 10h Mode 13h (320x200, 256-color)
;
;  ENHANCEMENTS ADDED:
;  1. MULTI-LEVEL SYSTEM (Levels 1-3, each unique layout & speed)
;  2. POWER-UP SYSTEM (Slow Ball, Fast Ball, Extra Life, Wide Paddle)
;  3. Level transition screen between levels
;============================================================

.MODEL SMALL
.STACK 4096

.DATA
    ;----------------------------------------------------------
    ;  Player state
    ;----------------------------------------------------------
    playerName   DB 20 DUP(0)
    nameLen      DB 0
    menuSel      DB 1

    ;----------------------------------------------------------
    ;  Game state
    ;----------------------------------------------------------
    ballX        DW 160
    ballY        DW 100
    ballDX       DW 1           ; initial rightward speed (overridden by SetLevelParams)
    ballDY       DW 0FFFFh      ; -1 (moving upward at start; overridden by SetLevelParams)
    paddleX      DW 136
    paddleW      DW 48
    lives        DB 3
    score        DW 0
    level        DB 1
    gameOver     DB 0
    brickGrid    DB 70 DUP(1)  ; 7 rows x 10 cols
    ballSpeed    DW 1           ; current base speed (overridden by SetLevelParams)
    gameWon      DB 0          ; 1 = player beat all 3 levels

    ;----------------------------------------------------------
    ;  NEW: Trail-erase tracking & pause state
    ;----------------------------------------------------------
    oldBallX     DW 160        ; ball position from previous frame
    oldBallY     DW 100
    oldPaddleX   DW 136        ; paddle X from previous frame
    oldPaddleW   DW 48         ; paddle width at last draw (for clean erase)
    gamePaused   DB 0          ; 1 = game is paused

    ;----------------------------------------------------------
    ;  NEW: Background save buffer for powerup sprite (8x8 = 64 bytes)
    ;  Saves pixels UNDER the powerup before drawing, restores on erase
    ;----------------------------------------------------------
    bgBuffer     DB 64 DUP(0)  ; saved pixels under powerup (8 wide x 8 tall)
    bgSavedX     DW 0          ; X position that was saved
    bgSavedY     DW 0          ; Y position that was saved

    ;----------------------------------------------------------
    ;  NEW: File I/O constants
    ;----------------------------------------------------------
    scoresFile   DB "SCORES.DAT",0   ; filename (null-terminated)
    s_paused     DB "  PAUSED  $"    ; pause banner text

    ;----------------------------------------------------------
    ;  LEVEL SYSTEM - Speed per level
    ;  Level 1: ballSpeedTable[0]=1 (slow)
    ;  Level 2: ballSpeedTable[1]=2 (medium)
    ;  Level 3: ballSpeedTable[2]=3 (fast)
    ;----------------------------------------------------------
    ballSpeedTable  DW 1, 1, 2   ; indexed by (level-1) - slowed down
    delayTable      DW 12000, 10000, 8000  ; delay counts per level - more delay = slower
    delayCount      DW 12000       ; active delay (set at level start)

    ;----------------------------------------------------------
    ;  LEVEL BRICK LAYOUTS
    ;  Each layout: 70 bytes (7 rows x 10 cols), 1=alive, 0=empty
    ;  Layout 1: Full grid (classic)
    ;  Layout 2: Checkerboard (harder - gaps mean fewer targets)
    ;  Layout 3: Diamond/X pattern (hardest - sparse)
    ;----------------------------------------------------------
    ; Level 1 - all bricks alive (standard)
    lvl1Grid  DB 1,1,1,1,1,1,1,1,1,1   ; row 0
              DB 1,1,1,1,1,1,1,1,1,1   ; row 1
              DB 1,1,1,1,1,1,1,1,1,1   ; row 2
              DB 1,1,1,1,1,1,1,1,1,1   ; row 3
              DB 1,1,1,1,1,1,1,1,1,1   ; row 4
              DB 1,1,1,1,1,1,1,1,1,1   ; row 5
              DB 1,1,1,1,1,1,1,1,1,1   ; row 6

    ; Level 2 - checkerboard pattern
    lvl2Grid  DB 1,0,1,0,1,0,1,0,1,0   ; row 0
              DB 0,1,0,1,0,1,0,1,0,1   ; row 1
              DB 1,0,1,0,1,0,1,0,1,0   ; row 2
              DB 0,1,0,1,0,1,0,1,0,1   ; row 3
              DB 1,0,1,0,1,0,1,0,1,0   ; row 4
              DB 0,1,0,1,0,1,0,1,0,1   ; row 5
              DB 1,0,1,0,1,0,1,0,1,0   ; row 6

    ; Level 3 - fortress pattern (walls + center)
    lvl3Grid  DB 1,1,1,1,1,1,1,1,1,1   ; row 0 (top wall solid)
              DB 1,0,0,0,0,0,0,0,0,1   ; row 1 (sides only)
              DB 1,0,1,1,1,1,1,1,0,1   ; row 2 (inner box)
              DB 1,0,1,0,0,0,0,1,0,1   ; row 3
              DB 1,0,1,1,1,1,1,1,0,1   ; row 4
              DB 1,0,0,0,0,0,0,0,0,1   ; row 5
              DB 1,1,1,1,1,1,1,1,1,1   ; row 6 (bottom wall solid)

    ;----------------------------------------------------------
    ;  POWER-UP SYSTEM
    ;  4 power-up types:
    ;    Type 0 = SLOW BALL  (cyan)    - reduces ball speed
    ;    Type 1 = FAST BALL  (red)     - increases ball speed
    ;    Type 2 = EXTRA LIFE (green)   - +1 life
    ;    Type 3 = WIDE PAD   (yellow)  - widens paddle
    ;----------------------------------------------------------
    puActive     DB 0          ; 1 if powerup falling
    puX          DW 0          ; powerup X position
    puY          DW 0          ; powerup Y position
    puType       DB 0          ; 0=slow,1=fast,2=life,3=wide
    puTimer      DW 0          ; timer for temporary effects
    puEffect     DB 0          ; 1 if a timed effect is active

    ; Original speed/width saved for restore after timed powerup
    savedSpeed   DW 1           ; saved speed for powerup restore (matches level 1)
    savedPadW    DW 48

    ; Ball speed modifier state
    ballSpeedMod DB 0          ; 0=normal,1=slow,2=fast

    ; Wide paddle active flag
    wideActive   DB 0

    ; Random seed (updated each frame via simple LCG)
    randSeed     DW 1234h

    ;----------------------------------------------------------
    ;  On-screen powerup label (non-blocking, shown while game runs)
    ;  puMsgActive=1 means label is currently visible on screen
    ;  puMsgTimer counts down frames (~180 frames @ ~60fps = ~3 sec)
    ;  puMsgType holds which label to draw (copied from puType on collect)
    ;----------------------------------------------------------
    puMsgActive  DB 0          ; 1 = label is on screen right now
    puMsgTimer   DW 0          ; countdown frames
    puMsgType    DB 0          ; label type to display (0-3)

    ;----------------------------------------------------------
    ;  High Score data
    ;----------------------------------------------------------
    hs1Name   DB "AHMED ALI    $"
    hs1Score  DB "09500$"
    hs2Name   DB "SARA KHAN    $"
    hs2Score  DB "08750$"
    hs3Name   DB "BILAL AHMED  $"
    hs3Score  DB "07200$"
    hs4Name   DB "ZARA MALIK   $"
    hs4Score  DB "06500$"
    hs5Name   DB "USMAN TARIQ  $"
    hs5Score  DB "05100$"
    topName   DB "ahmed ali     $"  ; 13 chars + $ = 14 bytes (matches hs1Name size)
    topScore  DB "09500$"            ; 5 digits + $ = 6 bytes (matches hs1Score size)

    ;----------------------------------------------------------
    ;  Score display buffer
    ;----------------------------------------------------------
    scoreBuf      DB "00000$"
    s_hi          DB "HI$"
    levelBuf      DB "1$"
    playerScoreBuf DB "00000$"
    s_hrP         DB "#P$"

    ;----------------------------------------------------------
    ;  Scan codes
    ;----------------------------------------------------------
    SC_UP     EQU 48h
    SC_DOWN   EQU 50h
    SC_LEFT   EQU 4Bh
    SC_RIGHT  EQU 4Dh
    SC_ENTER  EQU 1Ch
    SC_ESC    EQU 01h

    ;----------------------------------------------------------
    ;  VGA 256-color palette indices
    ;----------------------------------------------------------
    COL_BLACK    EQU 0
    COL_BLUE     EQU 1
    COL_GREEN    EQU 2
    COL_CYAN     EQU 3
    COL_RED      EQU 4
    COL_MAGENTA  EQU 5
    COL_BROWN    EQU 6
    COL_LGRAY    EQU 7
    COL_DGRAY    EQU 8
    COL_LBLUE    EQU 9
    COL_LGREEN   EQU 0Ah
    COL_LCYAN    EQU 0Bh
    COL_LRED     EQU 0Ch
    COL_LMAG     EQU 0Dh
    COL_YELLOW   EQU 0Eh
    COL_WHITE    EQU 0Fh
    COL_ORANGE   EQU 6

    ;----------------------------------------------------------
    ;  String data - Screen 1 (Title/Splash)
    ;----------------------------------------------------------
    s_title      DB "BRICK BREAKER$"
    s_subtitle   DB "CLASSIC ARCADE GAME$"
    s_edition    DB "ASSEMBLY VERSION$"
    s_presskey   DB ">>> PRESS ANY KEY TO START <<<$"

    ;----------------------------------------------------------
    ;  Screen 2 - Name Registration
    ;----------------------------------------------------------
    s_nreg    DB "player registration$"
    s_nsub    DB "Enter your name below$"
    s_nlabel  DB "NAME:$"
    s_nhint1  DB "BACKSPACE = Delete last character$"
    s_nhint2  DB "ENTER = Confirm and continue$"

    ;----------------------------------------------------------
    ;  Screen 3 - Main Menu
    ;----------------------------------------------------------
    s_mmain   DB "MAIN MENU$"
    s_mstart  DB "[1] START GAME$"
    s_minstr  DB "[2] INSTRUCTIONS$"
    s_mhigh   DB "[3] HIGH SCORES$"
    s_mexit   DB "[4] EXIT$"
    s_topscr  DB "Top scorer:$"

    ;----------------------------------------------------------
    ;  Screen 4 - Instructions
    ;----------------------------------------------------------
    s_ititle  DB "HOW TO PLAY$"
    s_ictrl   DB "CONTROLS$"
    s_ic1     DB "LEFT ARROW   Move paddle left$"
    s_ic2     DB "RIGHT ARROW  Move paddle right$"
    s_ic3     DB "ESC          Pause / return menu$"
    s_irules  DB "GAME RULES$"
    s_ir1     DB "Keep the ball in play w/ paddle$"
    s_ir2     DB "Destroy ALL bricks to advance level$"
    s_ir3     DB "Missing ball loses ONE life$"
    s_ir4     DB "3 lives total - game over when 0$"
    s_ibonus  DB "POWER-UPS$"
    s_ib1     DB "CYAN   drop  Slow Ball$"
    s_ib2     DB "RED    drop  Fast Ball$"
    s_ib3     DB "GREEN  drop  Extra Life$"
    s_ib4     DB "YELLOW drop  Wide Paddle$"
    s_iback   DB "Press ESC or ENTER to return$"

    ;----------------------------------------------------------
    ;  Screen 5 - Gameplay HUD
    ;----------------------------------------------------------
    s_lvl1    DB "LVL$"
    s_lives   DB "HP$"
    s_name    DB "NAME$"
    s_youstr  DB "SC$"
    s_ghint   DB "LEFT/RIGHT=Paddle  ESC=Menu$"

    ;----------------------------------------------------------
    ;  Level transition strings
    ;----------------------------------------------------------
    s_lvlClr  DB "LEVEL COMPLETE!$"
    s_lvlNxt  DB "GET READY FOR$"
    s_lvl2    DB "LEVEL 2$"
    s_lvl3    DB "LEVEL 3$"
    s_lvlSub2 DB "CHECKERBOARD LAYOUT$"
    s_lvlSub3 DB "FORTRESS LAYOUT$"
    s_spd2    DB "SPEED: MEDIUM$"
    s_spd3    DB "SPEED: FAST$"
    s_lvlCont DB "PRESS ANY KEY...$"

    ;----------------------------------------------------------
    ;  Power-up strings
    ;----------------------------------------------------------
    s_puSlow  DB "SLOW BALL!$"
    s_puFast  DB "FAST BALL!$"
    s_puLife  DB "EXTRA LIFE!$"
    s_puWide  DB "WIDE PADDLE!$"

    ;----------------------------------------------------------
    ;  Screen 6 - Leaderboard
    ;----------------------------------------------------------
    s_htitle   DB "HIGH SCORES$"
    s_hhead1   DB "RANK$"
    s_hhead2   DB "PLAYER NAME$"
    s_hhead3   DB "SCORE$"
    s_hr1      DB "#1$"
    s_hr2      DB "#2$"
    s_hr3      DB "#3$"
    s_hr4      DB "#4$"
    s_hr5      DB "#5$"
    s_hback    DB "PRESS ESC OR ENTER TO RETURN$"
    s_hteaser  DB "Beat the top score to claim #1!$"

    ;----------------------------------------------------------
    ;  Game Over screen strings
    ;----------------------------------------------------------
    s_goTitle  DB "GAME  OVER$"
    s_goSub    DB "You ran out of lives!$"
    s_goScore  DB "Final Score:$"
    s_goBack   DB "Press ESC or ENTER to return$"

    ;----------------------------------------------------------
    ;  Win Screen strings
    ;----------------------------------------------------------
    s_winTitle DB "YOU  WIN!$"
    s_winSub   DB "All 3 Levels Cleared!$"
    s_winScore DB "Final Score:$"
    s_winCong  DB "CONGRATULATIONS!$"
    s_winBack  DB "Press ESC or ENTER for menu$"

    ;----------------------------------------------------------
    ;  Brick row colors (7 rows) - change per level via code
    ;----------------------------------------------------------
    ; Level 1 colors (classic R/G/B)
    rowColorsL1  DB COL_RED, COL_LGREEN, COL_LBLUE, COL_RED, COL_LGREEN, COL_LBLUE, COL_RED
    ; Level 2 colors (warmer: orange/yellow/magenta)
    rowColorsL2  DB COL_YELLOW, COL_LMAG, COL_ORANGE, COL_YELLOW, COL_LMAG, COL_ORANGE, COL_YELLOW
    ; Level 3 colors (intense: white/cyan/lred)
    rowColorsL3  DB COL_WHITE, COL_LCYAN, COL_LRED, COL_WHITE, COL_LCYAN, COL_LRED, COL_WHITE

    ; Active row colors pointer (copied from level table at level start)
    rowColors  DB COL_RED, COL_LGREEN, COL_LBLUE, COL_RED, COL_LGREEN, COL_LBLUE, COL_RED

    ;----------------------------------------------------------
    ;  MOUSE SUPPORT
    ;  mouseAvail=1 means INT 33h driver found and reset OK
    ;----------------------------------------------------------
    mouseAvail   DB 0          ; 1 = mouse driver present
    mouseX       DW 0          ; raw mouse X from INT 33h

    ;----------------------------------------------------------
    ;  BALL TRAIL  (3 ghost positions, dark gray fading trail)
    ;  Ring buffer: trailHead points to slot to write NEXT
    ;----------------------------------------------------------
    trailX       DW 0, 0, 0
    trailY       DW 0, 0, 0
    trailHead    DB 0

    ;----------------------------------------------------------
    ;  BRICK BREAK FLASH  (white flash at broken brick, 2 frames)
    ;----------------------------------------------------------
    flashActive  DB 0
    flashX       DW 0
    flashY       DW 0
    flashTimer   DB 0

    ;----------------------------------------------------------
    ;  PADDLE HIT GLOW  (cyan glow line on paddle, ~4 frames)
    ;----------------------------------------------------------
    paddleGlow   DB 0

    ;----------------------------------------------------------
    ;  NEW ENHANCED VISUAL EFFECT STATE
    ;----------------------------------------------------------
    ; Paddle rainbow shimmer (5 frames on paddle hit)
    rainbowTimer DB 0          ; frames remaining for rainbow shimmer
    rainbowIdx   DB 0          ; color cycle index

    ; Score flash (yellow flash on score area, 4 frames)
    scoreFlash   DB 0          ; countdown frames for score area flash

    ; Hearts beat pulse (bright red for 3 frames on paddle hit)
    heartPulse   DB 0          ; countdown frames

    ; Ball color state  0=white 1=red/fast 2=cyan/slow
    ballColorState DB 0

    ; Wide paddle border blink
    ; (reuse wideActive + rainbowIdx for border color cycling)

    ; HUD divider color cycle counter (slow, every ~8 frames)
    hudColorTick DW 0          ; increments every frame
    hudColorIdx  DB 0          ; 0..4 cycles through colors

    ; Danger zone glow: 1 when ball Y > 155
    dangerGlow   DB 0

    ; Game-over fade: current fill row (top-down red fill)
    goFadeRow    DW 0

    ; Win burst: counter for celebration particles
    winBurstTick DB 0

    ; Trail ghost colors (4 slots: white,lgray,dgray,darker)
    ; We now have 4 trail positions (extend from 3 to 4)
    trailX4      DW 0          ; 4th trail slot X
    trailY4      DW 0          ; 4th trail slot Y

    ; Powerup spin border color index (cycling cyan/yellow/green/red)
    puSpinIdx    DB 0
    puSpinTick   DB 0          ; increment every frame, change color every 3

    ; Scanline toggle (alternate very dark rows in background)
    ; Scanlines are drawn once at DrawGameScreen, stored as is

    ; Level transition star animation seed / tick
    starTick     DB 0

.CODE

;============================================================
;  MACRO: Save/Restore all registers
;============================================================
SaveAll MACRO
    PUSH AX
    PUSH BX
    PUSH CX
    PUSH DX
    PUSH SI
    PUSH DI
    PUSH BP
    PUSH ES
ENDM

RestoreAll MACRO
    POP  ES
    POP  BP
    POP  DI
    POP  SI
    POP  DX
    POP  CX
    POP  BX
    POP  AX
ENDM

;============================================================
;  SetMode13 - Switch to 320x200 256-color Mode 13h
;============================================================
SetMode13 PROC
    MOV  AX, 0013h
    INT  10h
    RET
SetMode13 ENDP

;============================================================
;  SetTextMode - Switch back to 80x25 text mode
;============================================================
SetTextMode PROC
    MOV  AX, 0003h
    INT  10h
    RET
SetTextMode ENDP

;============================================================
;  FillRect - Fill a solid rectangle
;  Input: CX=X, DX=Y, SI=Width, DI=Height, AL=color
;============================================================
FillRect PROC
    PUSH AX
    PUSH BX
    PUSH CX
    PUSH DX
    PUSH SI
    PUSH DI
    PUSH BP

    MOV  BL, AL
    MOV  BP, DI

    FR_RowLoop:
        MOV  AX, DX
        MOV  DI, 320
        MUL  DI
        ADD  AX, CX
        MOV  DI, AX
        MOV  AL, BL
        PUSH CX
        MOV  CX, SI
        REP  STOSB
        POP  CX
        INC  DX
        DEC  BP
        JNZ  FR_RowLoop

    POP  BP
    POP  DI
    POP  SI
    POP  DX
    POP  CX
    POP  BX
    POP  AX
    RET
FillRect ENDP

;============================================================
;  HLine - Draw horizontal line
;  Input: CX=X, DX=Y, BX=Length, AL=color
;============================================================
HLine PROC
    PUSH AX
    PUSH BX
    PUSH CX
    PUSH DX
    PUSH DI

    PUSH AX
    MOV  AX, DX
    MOV  DI, 320
    MUL  DI
    ADD  AX, CX
    MOV  DI, AX
    POP  AX

    PUSH CX
    MOV  CX, BX
    REP  STOSB
    POP  CX

    POP  DI
    POP  DX
    POP  CX
    POP  BX
    POP  AX
    RET
HLine ENDP

;============================================================
;  FRect - Fill rectangle using HLine
;  Input: CX=X, DX=Y, SI=Width, DI=Height, AL=color
;============================================================
FRect PROC
    PUSH AX
    PUSH BX
    PUSH CX
    PUSH DX
    PUSH SI
    PUSH DI
    PUSH BP

    MOV  BP, DI

    FR_Row:
        MOV  BX, SI
        CALL HLine
        INC  DX
        DEC  BP
        JNZ  FR_Row

    POP  BP
    POP  DI
    POP  SI
    POP  DX
    POP  CX
    POP  BX
    POP  AX
    RET
FRect ENDP

;============================================================
;  DrawHLine - Draw horizontal line
;  Input: CX=X, DX=Y, SI=Length, AL=color
;============================================================
DrawHLine PROC
    PUSH AX
    PUSH BX
    PUSH CX
    PUSH DX
    PUSH SI
    PUSH DI

    MOV  BL, AL
    MOV  AX, DX
    MOV  DI, 320
    MUL  DI
    ADD  AX, CX
    MOV  DI, AX
    MOV  AL, BL
    MOV  CX, SI
    REP  STOSB

    POP  DI
    POP  SI
    POP  DX
    POP  CX
    POP  BX
    POP  AX
    RET
DrawHLine ENDP

;============================================================
;  DrawOutRect - Draw rectangle outline
;  Input: CX=X, DX=Y, SI=Width, DI=Height, AL=color
;============================================================
DrawOutRect PROC
    PUSH AX
    PUSH BX
    PUSH CX
    PUSH DX
    PUSH SI
    PUSH DI

    MOV  BL, AL

    PUSH DI
    CALL DrawHLine
    POP  DI

    PUSH DX
    PUSH DI
    ADD  DX, DI
    DEC  DX
    CALL DrawHLine
    POP  DI
    POP  DX

    MOV  BX, DI
    DOR_VLoop:
        PUSH CX
        PUSH DX
        PUSH SI
        MOV  SI, 1
        MOV  AL, BL
        CALL DrawHLine
        POP  SI
        PUSH SI
        MOV  AX, CX
        ADD  AX, SI
        DEC  AX
        MOV  CX, AX
        MOV  SI, 1
        MOV  AL, BL
        CALL DrawHLine
        POP  SI
        POP  DX
        POP  CX
        INC  DX
        DEC  BX
        JNZ  DOR_VLoop

    POP  DI
    POP  SI
    POP  DX
    POP  CX
    POP  BX
    POP  AX
    RET
DrawOutRect ENDP

;============================================================
;  GotoXY - Position text cursor
;  Input: DH=row, DL=col
;============================================================
GotoXY PROC
    PUSH AX
    PUSH BX
    MOV  AH, 02h
    MOV  BH, 0
    INT  10h
    POP  BX
    POP  AX
    RET
GotoXY ENDP

;============================================================
;  PutChar13 - Print one character in gfx mode
;  Input: AL=char, BL=color, DH=row, DL=col
;============================================================
PutChar13 PROC
    PUSH AX
    PUSH BX
    PUSH CX
    CALL GotoXY
    MOV  AH, 09h
    MOV  BH, 0
    MOV  CX, 1
    INT  10h
    POP  CX
    POP  BX
    POP  AX
    RET
PutChar13 ENDP

;============================================================
;  PutStr13 - Print $-terminated string
;  Input: SI=string offset, DH=row, DL=col, BL=color
;============================================================
PutStr13 PROC
    PUSH AX
    PUSH BX
    PUSH CX
    PUSH DX
    PUSH SI

    CALL GotoXY
    PS13_Loop:
        MOV  AL, [SI]
        CMP  AL, '$'
        JE   PS13_Done
        MOV  AH, 09h
        MOV  BH, 0
        MOV  CX, 1
        INT  10h
        INC  DL
        CALL GotoXY
        INC  SI
        JMP  PS13_Loop
    PS13_Done:

    POP  SI
    POP  DX
    POP  CX
    POP  BX
    POP  AX
    RET
PutStr13 ENDP

;============================================================
;  PutNameStr - Print player name (null-terminated)
;  Input: DH=row, DL=col, BL=color
;============================================================
PutNameStr PROC
    PUSH AX
    PUSH BX
    PUSH CX
    PUSH DX
    PUSH SI

    MOV  SI, OFFSET playerName
    CALL GotoXY
    PNS_Loop:
        MOV  AL, [SI]
        CMP  AL, 0
        JE   PNS_Done
        MOV  AH, 09h
        MOV  BH, 0
        MOV  CX, 1
        INT  10h
        INC  DL
        CALL GotoXY
        INC  SI
        JMP  PNS_Loop
    PNS_Done:

    POP  SI
    POP  DX
    POP  CX
    POP  BX
    POP  AX
    RET
PutNameStr ENDP

;============================================================
;  WaitAnyKey - Wait for any key press
;============================================================
WaitAnyKey PROC
    MOV  AH, 00h
    INT  16h
    RET
WaitAnyKey ENDP

;============================================================
;  ClearScreen13 - Fill entire 320x200 screen with color
;  Input: AL=color
;============================================================
ClearScreen13 PROC
    PUSH AX
    PUSH CX
    PUSH DI
    PUSH ES

    MOV  BX, 0A000h
    MOV  ES, BX
    MOV  DI, 0
    MOV  CX, 64000
    REP  STOSB

    POP  ES
    POP  DI
    POP  CX
    POP  AX
    RET
ClearScreen13 ENDP

;============================================================
;  DrawBrick - Draw a single brick with shine on top edge
;  Input: CX=X, DX=Y, AL=color
;============================================================
DrawBrick PROC
    PUSH AX
    PUSH BX
    PUSH SI
    PUSH DI

    ; Draw full brick body
    MOV  BL, AL
    MOV  SI, 30
    MOV  DI, 14
    CALL FRect

    ; Shine: bright top edge (1 pixel tall, 28 pixels wide, offset +1 from left)
    PUSH CX
    INC  CX             ; X+1
    MOV  AL, COL_WHITE
    MOV  SI, 28
    MOV  DI, 1
    CALL FRect
    POP  CX

    MOV  AL, BL

    POP  DI
    POP  SI
    POP  BX
    POP  AX
    RET
DrawBrick ENDP


;============================================================
;  DrawLiveBricks - Draw all alive bricks from brickGrid[]
;  Uses current rowColors table
;============================================================
DrawLiveBricks PROC
    PUSH AX
    PUSH BX
    PUSH CX
    PUSH DX
    PUSH SI
    PUSH DI

    MOV  SI, 0

    DLB_Loop:
        CMP  SI, 70
        JGE  DLB_Done

        MOV  BX, OFFSET brickGrid
        ADD  BX, SI
        MOV  AL, [BX]
        CMP  AL, 0
        JE   DLB_Next

        MOV  AX, SI
        CALL GetBrickXY

        PUSH CX
        PUSH DX

        MOV  AX, SI
        MOV  AH, 0
        MOV  BL, 10
        DIV  BL
        MOV  BH, 0
        MOV  BL, AL

        MOV  AL, rowColors[BX]

        POP  DX
        POP  CX

        CALL DrawBrick

    DLB_Next:
        INC  SI
        JMP  DLB_Loop

    DLB_Done:
    POP  DI
    POP  SI
    POP  DX
    POP  CX
    POP  BX
    POP  AX
    RET
DrawLiveBricks ENDP

;============================================================
;  DrawDecoBackground - Plain black background
;============================================================
DrawDecoBackground PROC
    SaveAll
    MOV  AL, COL_BLACK
    CALL ClearScreen13
    RestoreAll
    RET
DrawDecoBackground ENDP

;============================================================
;  SCREEN 1 - TITLE / SPLASH SCREEN
;============================================================
DrawSplash PROC
    SaveAll

    MOV  AL, COL_BLACK
    CALL ClearScreen13

    MOV  AL, COL_LGRAY
    MOV  CX, 60
    MOV  DX, 20
    MOV  SI, 200
    MOV  DI, 45
    CALL FillRect
    MOV  AL, COL_CYAN
    MOV  CX, 60
    MOV  DX, 20
    MOV  SI, 200
    MOV  DI, 45
    CALL DrawOutRect
    MOV  AL, COL_CYAN
    MOV  CX, 61
    MOV  DX, 21
    MOV  SI, 198
    MOV  DI, 43
    CALL DrawOutRect

    MOV  DH, 3
    MOV  DL, 13
    MOV  BL, COL_LRED
    MOV  SI, OFFSET s_title
    CALL PutStr13

    MOV  DH, 4
    MOV  DL, 10
    MOV  BL, COL_BLUE
    MOV  SI, OFFSET s_subtitle
    CALL PutStr13

    MOV  DH, 5
    MOV  DL, 12
    MOV  BL, COL_CYAN
    MOV  SI, OFFSET s_edition
    CALL PutStr13

    MOV  AL, COL_LBLUE
    MOV  CX, 154
    MOV  DX, 106
    MOV  SI, 6
    MOV  DI, 6
    CALL FillRect
    MOV  AL, COL_WHITE
    MOV  CX, 154
    MOV  DX, 106
    MOV  SI, 6
    MOV  DI, 6
    CALL DrawOutRect

    MOV  AL, COL_CYAN
    MOV  CX, 116
    MOV  DX, 115
    MOV  SI, 80
    MOV  DI, 5
    CALL FillRect
    MOV  AL, COL_WHITE
    MOV  CX, 116
    MOV  DX, 115
    MOV  SI, 80
    MOV  DI, 5
    CALL DrawOutRect

    MOV  AL, COL_BLACK
    MOV  CX, 20
    MOV  DX, 183
    MOV  SI, 280
    MOV  DI, 12
    CALL FillRect
    MOV  AL, COL_YELLOW
    MOV  CX, 20
    MOV  DX, 183
    MOV  SI, 280
    MOV  DI, 12
    CALL DrawOutRect
    MOV  DH, 23
    MOV  DL, 4
    MOV  BL, COL_YELLOW
    MOV  SI, OFFSET s_presskey
    CALL PutStr13

    RestoreAll
    RET
DrawSplash ENDP

;============================================================
;  SCREEN 2 - PLAYER REGISTRATION
;============================================================
DrawNameScreen PROC
    SaveAll

    MOV  AL, COL_BLACK
    CALL ClearScreen13

    MOV  AL, COL_BLUE
    MOV  CX, 0
    MOV  DX, 0
    MOV  SI, 12
    MOV  DI, 200
    CALL FillRect
    MOV  AL, COL_BLUE
    MOV  CX, 308
    MOV  DX, 0
    MOV  SI, 12
    MOV  DI, 200
    CALL FillRect

    MOV  AL, COL_BLUE
    MOV  CX, 50
    MOV  DX, 25
    MOV  SI, 220
    MOV  DI, 28
    CALL FillRect
    MOV  AL, COL_CYAN
    MOV  CX, 50
    MOV  DX, 25
    MOV  SI, 220
    MOV  DI, 28
    CALL DrawOutRect

    MOV  DH, 4
    MOV  DL, 10
    MOV  BL, COL_YELLOW
    MOV  SI, OFFSET s_nreg
    CALL PutStr13

    MOV  DH, 5
    MOV  DL, 9
    MOV  BL, COL_WHITE
    MOV  SI, OFFSET s_nsub
    CALL PutStr13

    MOV  AL, COL_YELLOW
    MOV  CX, 152
    MOV  DX, 56
    MOV  SI, 16
    MOV  DI, 14
    CALL FillRect
    MOV  AL, COL_BLACK
    MOV  CX, 155
    MOV  DX, 60
    MOV  SI, 3
    MOV  DI, 3
    CALL FillRect
    MOV  AL, COL_BLACK
    MOV  CX, 162
    MOV  DX, 60
    MOV  SI, 3
    MOV  DI, 3
    CALL FillRect
    MOV  AL, COL_BLUE
    MOV  CX, 148
    MOV  DX, 70
    MOV  SI, 24
    MOV  DI, 12
    CALL FillRect
    MOV  AL, COL_LBLUE
    MOV  CX, 148
    MOV  DX, 70
    MOV  SI, 24
    MOV  DI, 12
    CALL DrawOutRect

    MOV  AL, COL_BLACK
    MOV  CX, 40
    MOV  DX, 96
    MOV  SI, 240
    MOV  DI, 20
    CALL FillRect
    MOV  AL, COL_CYAN
    MOV  CX, 40
    MOV  DX, 96
    MOV  SI, 240
    MOV  DI, 20
    CALL DrawOutRect
    MOV  AL, COL_CYAN
    MOV  CX, 41
    MOV  DX, 97
    MOV  SI, 238
    MOV  DI, 18
    CALL DrawOutRect

    MOV  DH, 13
    MOV  DL, 6
    MOV  BL, COL_YELLOW
    MOV  SI, OFFSET s_nlabel
    CALL PutStr13

    MOV  AL, COL_BLACK
    MOV  CX, 40
    MOV  DX, 120
    MOV  SI, 240
    MOV  DI, 22
    CALL FillRect
    MOV  AL, COL_LGRAY
    MOV  CX, 40
    MOV  DX, 120
    MOV  SI, 240
    MOV  DI, 22
    CALL DrawOutRect

    MOV  DH, 16
    MOV  DL, 6
    MOV  BL, COL_YELLOW
    MOV  SI, OFFSET s_nhint1
    CALL PutStr13

    MOV  DH, 17
    MOV  DL, 6
    MOV  BL, COL_WHITE
    MOV  SI, OFFSET s_nhint2
    CALL PutStr13

    RestoreAll
    RET
DrawNameScreen ENDP

;============================================================
;  NameInput - Handle player name entry
;============================================================
NameInput PROC
    SaveAll

    MOV  AL, 0
    MOV  nameLen, AL
    MOV  CX, 20
    MOV  SI, OFFSET playerName
    NI_Clear:
        MOV  BYTE PTR [SI], 0
        INC  SI
        LOOP NI_Clear

    CALL DrawNameScreen

    MOV  DH, 13
    MOV  DL, 12
    MOV  AL, '_'
    MOV  BL, COL_YELLOW
    CALL PutChar13

    NI_Loop:
        MOV  AH, 00h
        INT  16h

        CMP  AH, SC_ENTER
        JE salsa12
JMP NI_NotEnter
  salsa12:      ; Validate: name must not be empty
        CMP  nameLen, 0
        JE salsa13
JMP NI_Done        ; has chars -> proceed
   salsa13:     ; Empty name: show error message on row 19, loop back
        MOV  DH, 19
        MOV  DL, 5
        MOV  BL, COL_LRED
        MOV  AL, 'P'
        CALL PutChar13
        INC  DL
        MOV  AL, 'l'
        CALL PutChar13
        INC  DL
        MOV  AL, 'e'
        CALL PutChar13
        INC  DL
        MOV  AL, 'a'
        CALL PutChar13
        INC  DL
        MOV  AL, 's'
        CALL PutChar13
        INC  DL
        MOV  AL, 'e'
        CALL PutChar13
        INC  DL
        MOV  AL, ' '
        CALL PutChar13
        INC  DL
        MOV  AL, 'e'
        CALL PutChar13
        INC  DL
        MOV  AL, 'n'
        CALL PutChar13
        INC  DL
        MOV  AL, 't'
        CALL PutChar13
        INC  DL
        MOV  AL, 'e'
        CALL PutChar13
        INC  DL
        MOV  AL, 'r'
        CALL PutChar13
        INC  DL
        MOV  AL, ' '
        CALL PutChar13
        INC  DL
        MOV  AL, 'a'
        CALL PutChar13
        INC  DL
        MOV  AL, ' '
        CALL PutChar13
        INC  DL
        MOV  AL, 'n'
        CALL PutChar13
        INC  DL
        MOV  AL, 'a'
        CALL PutChar13
        INC  DL
        MOV  AL, 'm'
        CALL PutChar13
        INC  DL
        MOV  AL, 'e'
        CALL PutChar13
        INC  DL
        MOV  AL, ' '
        CALL PutChar13
        INC  DL
        MOV  AL, 't'
        CALL PutChar13
        INC  DL
        MOV  AL, 'o'
        CALL PutChar13
        INC  DL
        MOV  AL, ' '
        CALL PutChar13
        INC  DL
        MOV  AL, 'p'
        CALL PutChar13
        INC  DL
        MOV  AL, 'l'
        CALL PutChar13
        INC  DL
        MOV  AL, 'a'
        CALL PutChar13
        INC  DL
        MOV  AL, 'y'
        CALL PutChar13
        INC  DL
        MOV  AL, '!'
        CALL PutChar13
        JMP  NI_Loop
        NI_NotEnter:

        CMP  AH, SC_ESC
        JNE  NI_NotEsc
        JMP  NI_Done
        NI_NotEsc:

        CMP  AH, 0Eh
        JNE  NI_NotBS
        JMP  NI_BS
        NI_NotBS:

        CMP  AL, 20h
        JAE salsa14
JMP   NI_Loop
   salsa14:     CMP  AL, 7Eh
        JBE salsa15
JMP  NI_Loop
salsa15:
        MOV  BL, nameLen
        CMP  BL, 15            ; FIX: limit to 15 chars (spec says 12-15)
        JL salsa16
JMP NI_Loop
salsa16:
        PUSH AX
        MOV  BL, nameLen
        MOV  BH, 0
        MOV  SI, OFFSET playerName
        ADD  SI, BX
        POP  AX
        MOV  [SI], AL
        INC  nameLen

        ; Clear error message row 19 when first character is typed
        CMP  nameLen, 1
        JNE  NI_NoErrClr
        PUSH AX
        PUSH BX
        PUSH CX
        PUSH DX
        PUSH SI
        MOV  DH, 19
        MOV  DL, 5
        MOV  BL, COL_BLACK
        MOV  CX, 27        ; overwrite 27 chars with spaces
        NI_ClrErr:
            MOV  AL, ' '
            CALL PutChar13
            INC  DL
            LOOP NI_ClrErr
        POP  SI
        POP  DX
        POP  CX
        POP  BX
        POP  AX
        NI_NoErrClr:

        MOV  DH, 13
        MOV  DL, 12
        MOV  BL, nameLen
        DEC  BL
        ADD  DL, BL
        MOV  AL, ' '
        MOV  BL, COL_BLACK
        CALL PutChar13

        MOV  DH, 13
        MOV  DL, 12
        MOV  BL, nameLen
        DEC  BL
        ADD  DL, BL
        MOV  BL, nameLen
        DEC  BL
        MOV  BH, 0
        MOV  SI, OFFSET playerName
        ADD  SI, BX
        MOV  AL, [SI]
        MOV  BL, COL_WHITE
        CALL PutChar13

        MOV  DH, 13
        MOV  DL, 12
        MOV  BL, nameLen
        ADD  DL, BL
        MOV  AL, '_'
        MOV  BL, COL_YELLOW
        CALL PutChar13

        JMP  NI_Loop

    NI_BS:
        MOV  BL, nameLen
        CMP  BL, 0
        JNE  NI_BSDoIt
        JMP  NI_Loop
        NI_BSDoIt:
        MOV  DH, 13
        MOV  DL, 12
        MOV  BH, 0
        MOV  BL, nameLen
        ADD  DL, BL
        MOV  AL, ' '
        MOV  BL, COL_BLACK
        CALL PutChar13

        DEC  nameLen
        MOV  BL, nameLen
        MOV  BH, 0
        MOV  SI, OFFSET playerName
        ADD  SI, BX
        MOV  BYTE PTR [SI], 0

        MOV  DH, 13
        MOV  DL, 12
        MOV  BL, nameLen
        ADD  DL, BL
        MOV  AL, ' '
        MOV  BL, COL_BLACK
        CALL PutChar13

        MOV  DH, 13
        MOV  DL, 12
        MOV  BL, nameLen
        ADD  DL, BL
        MOV  AL, '_'
        MOV  BL, COL_YELLOW
        CALL PutChar13

        JMP  NI_Loop

    NI_Done:
        MOV  DH, 13
        MOV  DL, 12
        MOV  BH, 0
        MOV  BL, nameLen
        ADD  DL, BL
        MOV  AL, ' '
        MOV  BL, COL_BLACK
        CALL PutChar13

    RestoreAll
    RET
NameInput ENDP

;============================================================
;  SCREEN 3 - MAIN MENU
;============================================================
DrawMainMenu PROC
    SaveAll

    CALL DrawDecoBackground

    MOV  AL, COL_BLUE
    MOV  CX, 90
    MOV  DX, 20
    MOV  SI, 130
    MOV  DI, 160
    CALL FillRect
    MOV  AL, COL_LBLUE
    MOV  CX, 90
    MOV  DX, 20
    MOV  SI, 130
    MOV  DI, 160
    CALL DrawOutRect
    MOV  AL, COL_LBLUE
    MOV  CX, 91
    MOV  DX, 21
    MOV  SI, 128
    MOV  DI, 158
    CALL DrawOutRect

    MOV  AL, COL_LMAG
    MOV  CX, 95
    MOV  DX, 30
    MOV  SI, 120
    MOV  DI, 18
    CALL FillRect
    MOV  AL, COL_BLACK
    MOV  CX, 95
    MOV  DX, 30
    MOV  SI, 120
    MOV  DI, 18
    CALL DrawOutRect
    MOV  DH, 4
    MOV  DL, 15
    MOV  BL, COL_WHITE
    MOV  SI, OFFSET s_mmain
    CALL PutStr13

    MOV  AL, COL_LMAG
    MOV  CX, 95
    MOV  DX, 55
    MOV  SI, 120
    MOV  DI, 18
    CALL FillRect
    MOV  AL, COL_BLACK
    MOV  CX, 95
    MOV  DX, 55
    MOV  SI, 120
    MOV  DI, 18
    CALL DrawOutRect
    MOV  DH, 8
    MOV  DL, 12
    MOV  BL, COL_WHITE
    MOV  SI, OFFSET s_mstart
    CALL PutStr13

    MOV  AL, COL_LMAG
    MOV  CX, 95
    MOV  DX, 80
    MOV  SI, 120
    MOV  DI, 18
    CALL FillRect
    MOV  AL, COL_BLACK
    MOV  CX, 95
    MOV  DX, 80
    MOV  SI, 120
    MOV  DI, 18
    CALL DrawOutRect
    MOV  DH, 11
    MOV  DL, 11
    MOV  BL, COL_WHITE
    MOV  SI, OFFSET s_minstr
    CALL PutStr13

    MOV  AL, COL_LMAG
    MOV  CX, 95
    MOV  DX, 105
    MOV  SI, 120
    MOV  DI, 18
    CALL FillRect
    MOV  AL, COL_BLACK
    MOV  CX, 95
    MOV  DX, 105
    MOV  SI, 120
    MOV  DI, 18
    CALL DrawOutRect
    MOV  DH, 14
    MOV  DL, 12
    MOV  BL, COL_WHITE
    MOV  SI, OFFSET s_mhigh
    CALL PutStr13

    MOV  AL, COL_LMAG
    MOV  CX, 95
    MOV  DX, 130
    MOV  SI, 120
    MOV  DI, 18
    CALL FillRect
    MOV  AL, COL_BLACK
    MOV  CX, 95
    MOV  DX, 130
    MOV  SI, 120
    MOV  DI, 18
    CALL DrawOutRect
    MOV  DH, 17
    MOV  DL, 15
    MOV  BL, COL_WHITE
    MOV  SI, OFFSET s_mexit
    CALL PutStr13

    CALL HighlightMenuBtn

    MOV  AL, COL_DGRAY
    MOV  CX, 230
    MOV  DX, 20
    MOV  SI, 80
    MOV  DI, 160
    CALL FillRect
    MOV  AL, COL_LRED
    MOV  CX, 230
    MOV  DX, 20
    MOV  SI, 80
    MOV  DI, 160
    CALL DrawOutRect

    MOV  AL, COL_YELLOW
    MOV  CX, 245
    MOV  DX, 30
    MOV  SI, 50
    MOV  DI, 35
    CALL FillRect
    MOV  AL, COL_LRED
    MOV  CX, 245
    MOV  DX, 30
    MOV  SI, 50
    MOV  DI, 35
    CALL DrawOutRect
    MOV  AL, COL_RED
    MOV  CX, 262
    MOV  DX, 65
    MOV  SI, 16
    MOV  DI, 8
    CALL FillRect
    MOV  AL, COL_RED
    MOV  CX, 253
    MOV  DX, 73
    MOV  SI, 34
    MOV  DI, 4
    CALL FillRect

    MOV  DH, 10
    MOV  DL, 29
    MOV  BL, COL_YELLOW
    MOV  SI, OFFSET s_topscr
    CALL PutStr13

    MOV  DH, 12
    MOV  DL, 29
    MOV  BL, COL_WHITE
    MOV  SI, OFFSET topName
    CALL PutStr13

    MOV  DH, 13
    MOV  DL, 29
    MOV  BL, COL_CYAN
    MOV  SI, OFFSET topScore
    CALL PutStr13

    RestoreAll
    RET
DrawMainMenu ENDP

;============================================================
;  HighlightMenuBtn
;============================================================
HighlightMenuBtn PROC
    SaveAll

    MOV  AL, menuSel
    MOV  AH, 0
    DEC  AL
    MOV  BX, 25
    MUL  BX
    ADD  AX, 55
    MOV  DX, AX

    MOV  AL, COL_CYAN
    MOV  CX, 95
    MOV  SI, 120
    MOV  DI, 18
    CALL FillRect
    MOV  AL, COL_WHITE
    MOV  CX, 95
    MOV  SI, 120
    MOV  DI, 18
    CALL DrawOutRect

    MOV  BL, COL_BLUE
    MOV  AL, menuSel
    CMP  AL, 1
    JNE  HMB_2
    MOV  DH, 8
    MOV  DL, 12
    MOV  SI, OFFSET s_mstart
    JMP  HMB_Print
    HMB_2:
    CMP  AL, 2
    JNE  HMB_3
    MOV  DH, 11
    MOV  DL, 11
    MOV  SI, OFFSET s_minstr
    JMP  HMB_Print
    HMB_3:
    CMP  AL, 3
    JNE  HMB_4
    MOV  DH, 14
    MOV  DL, 12
    MOV  SI, OFFSET s_mhigh
    JMP  HMB_Print
    HMB_4:
    MOV  DH, 17
    MOV  DL, 15
    MOV  SI, OFFSET s_mexit

    HMB_Print:
    CALL PutStr13

    RestoreAll
    RET
HighlightMenuBtn ENDP

;============================================================
;  MenuNavigate
;============================================================
MenuNavigate PROC
    PUSH BX
    PUSH CX
    PUSH DX
    PUSH SI

    CALL DrawMainMenu

    MNav_Loop:
        MOV  AH, 00h
        INT  16h

        CMP  AL, '1'
        JNE  MNav_Chk2
        MOV  menuSel, 1
        MOV  AL, 1
        JMP  MNav_Done
        MNav_Chk2:
        CMP  AL, '2'
        JNE  MNav_Chk3
        MOV  menuSel, 2
        MOV  AL, 2
        JMP  MNav_Done
        MNav_Chk3:
        CMP  AL, '3'
        JNE  MNav_Chk4
        MOV  menuSel, 3
        MOV  AL, 3
        JMP  MNav_Done
        MNav_Chk4:
        CMP  AL, '4'
        JNE  MNav_ChkUp
        MOV  menuSel, 4
        MOV  AL, 4
        JMP  MNav_Done

        MNav_ChkUp:
        CMP  AH, SC_UP
        JNE  MNav_ChkDn
        CMP  menuSel, 1
        JE   MNav_Loop
        DEC  menuSel
        CALL DrawMainMenu
        JMP  MNav_Loop

    MNav_ChkDn:
        CMP  AH, SC_DOWN
        JNE  MNav_ChkEnt
        CMP  menuSel, 4
        JE   MNav_Loop
        INC  menuSel
        CALL DrawMainMenu
        JMP  MNav_Loop

    MNav_ChkEnt:
        CMP  AH, SC_ENTER
        JNE  MNav_Loop
        MOV  AL, menuSel

    MNav_Done:
    POP  SI
    POP  DX
    POP  CX
    POP  BX
    RET
MenuNavigate ENDP

;============================================================
;  SCREEN 4 - INSTRUCTIONS
;============================================================
DrawInstructions PROC
    SaveAll

    MOV  AL, COL_BLACK
    CALL ClearScreen13

    MOV  AL, COL_BLUE
    MOV  CX, 0
    MOV  DX, 0
    MOV  SI, 14
    MOV  DI, 200
    CALL FillRect
    MOV  AL, COL_BLUE
    MOV  CX, 306
    MOV  DX, 0
    MOV  SI, 14
    MOV  DI, 200
    CALL FillRect

    MOV  AL, COL_DGRAY
    MOV  CX, 14
    MOV  DX, 2
    MOV  SI, 292
    MOV  DI, 12
    CALL FillRect
    MOV  AL, COL_WHITE
    MOV  CX, 14
    MOV  DX, 2
    MOV  SI, 292
    MOV  DI, 12
    CALL DrawOutRect
    MOV  DH, 0
    MOV  DL, 15
    MOV  BL, COL_YELLOW
    MOV  SI, OFFSET s_ititle
    CALL PutStr13

    ; CONTROLS box
    MOV  AL, COL_BLACK
    MOV  CX, 14
    MOV  DX, 16
    MOV  SI, 292
    MOV  DI, 56
    CALL FillRect
    MOV  AL, COL_YELLOW
    MOV  CX, 14
    MOV  DX, 16
    MOV  SI, 292
    MOV  DI, 56
    CALL DrawOutRect
    MOV  DH, 2
    MOV  DL, 2
    MOV  BL, COL_YELLOW
    MOV  SI, OFFSET s_ictrl
    CALL PutStr13
    MOV  DH, 3
    MOV  DL, 2
    MOV  BL, COL_WHITE
    MOV  SI, OFFSET s_ic1
    CALL PutStr13
    MOV  DH, 4
    MOV  DL, 2
    MOV  BL, COL_WHITE
    MOV  SI, OFFSET s_ic2
    CALL PutStr13
    MOV  DH, 5
    MOV  DL, 2
    MOV  BL, COL_WHITE
    MOV  SI, OFFSET s_ic3
    CALL PutStr13

    ; GAME RULES box
    MOV  AL, COL_BLACK
    MOV  CX, 14
    MOV  DX, 74
    MOV  SI, 292
    MOV  DI, 64
    CALL FillRect
    MOV  AL, COL_CYAN
    MOV  CX, 14
    MOV  DX, 74
    MOV  SI, 292
    MOV  DI, 64
    CALL DrawOutRect
    MOV  DH, 9
    MOV  DL, 2
    MOV  BL, COL_CYAN
    MOV  SI, OFFSET s_irules
    CALL PutStr13
    MOV  DH, 10
    MOV  DL, 2
    MOV  BL, COL_WHITE
    MOV  SI, OFFSET s_ir1
    CALL PutStr13
    MOV  DH, 11
    MOV  DL, 2
    MOV  BL, COL_WHITE
    MOV  SI, OFFSET s_ir2
    CALL PutStr13
    MOV  DH, 12
    MOV  DL, 2
    MOV  BL, COL_WHITE
    MOV  SI, OFFSET s_ir3
    CALL PutStr13
    MOV  DH, 13
    MOV  DL, 2
    MOV  BL, COL_WHITE
    MOV  SI, OFFSET s_ir4
    CALL PutStr13

    ; POWER-UPS box (updated for 4 types)
    MOV  AL, COL_BLACK
    MOV  CX, 14
    MOV  DX, 140
    MOV  SI, 292
    MOV  DI, 48
    CALL FillRect
    MOV  AL, COL_LMAG
    MOV  CX, 14
    MOV  DX, 140
    MOV  SI, 292
    MOV  DI, 48
    CALL DrawOutRect
    MOV  DH, 18
    MOV  DL, 2
    MOV  BL, COL_LMAG
    MOV  SI, OFFSET s_ibonus
    CALL PutStr13
    MOV  DH, 19
    MOV  DL, 2
    MOV  BL, COL_CYAN
    MOV  SI, OFFSET s_ib1
    CALL PutStr13
    MOV  DH, 20
    MOV  DL, 2
    MOV  BL, COL_LRED
    MOV  SI, OFFSET s_ib2
    CALL PutStr13
    MOV  DH, 21
    MOV  DL, 2
    MOV  BL, COL_LGREEN
    MOV  SI, OFFSET s_ib3
    CALL PutStr13
    MOV  DH, 22
    MOV  DL, 2
    MOV  BL, COL_YELLOW
    MOV  SI, OFFSET s_ib4
    CALL PutStr13

    MOV  AL, COL_DGRAY
    MOV  CX, 14
    MOV  DX, 190
    MOV  SI, 292
    MOV  DI, 10
    CALL FillRect
    MOV  AL, COL_WHITE
    MOV  CX, 14
    MOV  DX, 190
    MOV  SI, 292
    MOV  DI, 10
    CALL DrawOutRect
    MOV  DH, 24
    MOV  DL, 9
    MOV  BL, COL_YELLOW
    MOV  SI, OFFSET s_iback
    CALL PutStr13

    RestoreAll
    RET
DrawInstructions ENDP

;============================================================
;  InstrWait
;============================================================
InstrWait PROC
    IW_Loop:
        MOV  AH, 00h
        INT  16h
        CMP  AH, SC_ESC
        JE   IW_Done
        CMP  AH, SC_ENTER
        JNE  IW_Loop
    IW_Done:
        RET
InstrWait ENDP

;============================================================
;  SCREEN 5 - GAMEPLAY
;============================================================
DrawGameScreen PROC
    SaveAll

    MOV  AL, COL_BLACK
    CALL ClearScreen13

    ; HUD bar
    MOV  AL, COL_BLACK
    MOV  CX, 0
    MOV  DX, 0
    MOV  SI, 320
    MOV  DI, 15
    CALL FillRect

    ; Dividers
    MOV  AL, COL_WHITE
    MOV  CX, 80
    MOV  DX, 0
    MOV  SI, 1
    MOV  DI, 15
    CALL FillRect
    MOV  AL, COL_WHITE
    MOV  CX, 160
    MOV  DX, 0
    MOV  SI, 1
    MOV  DI, 15
    CALL FillRect
    MOV  AL, COL_WHITE
    MOV  CX, 240
    MOV  DX, 0
    MOV  SI, 1
    MOV  DI, 15
    CALL FillRect

    ; SEG 1: LVL
    MOV  DH, 0
    MOV  DL, 0
    MOV  BL, COL_CYAN
    MOV  AL, 'L'
    CALL PutChar13
    INC  DL
    MOV  AL, 'V'
    CALL PutChar13
    INC  DL
    MOV  AL, 'L'
    CALL PutChar13
    INC  DL
    MOV  AL, ':'
    CALL PutChar13
    INC  DL
    MOV  BL, COL_YELLOW
    MOV  AL, level
    ADD  AL, '0'
    CALL PutChar13

    ; SEG 2: HP
    MOV  DH, 0
    MOV  DL, 10
    MOV  BL, COL_LRED
    MOV  AL, 'H'
    CALL PutChar13
    INC  DL
    MOV  AL, 'P'
    CALL PutChar13
    INC  DL
    MOV  BL, COL_WHITE
    MOV  AL, ':'
    CALL PutChar13
    MOV  AL, COL_LRED
    MOV  CX, 104
    MOV  DX, 3
    MOV  SI, 8
    MOV  DI, 8
    CALL FillRect
    MOV  AL, COL_WHITE
    MOV  CX, 104
    MOV  DX, 3
    MOV  SI, 8
    MOV  DI, 8
    CALL DrawOutRect
    MOV  AL, COL_LRED
    MOV  CX, 114
    MOV  DX, 3
    MOV  SI, 8
    MOV  DI, 8
    CALL FillRect
    MOV  AL, COL_WHITE
    MOV  CX, 114
    MOV  DX, 3
    MOV  SI, 8
    MOV  DI, 8
    CALL DrawOutRect
    MOV  AL, COL_LRED
    MOV  CX, 124
    MOV  DX, 3
    MOV  SI, 8
    MOV  DI, 8
    CALL FillRect
    MOV  AL, COL_WHITE
    MOV  CX, 124
    MOV  DX, 3
    MOV  SI, 8
    MOV  DI, 8
    CALL DrawOutRect

    ; SEG 3: NAME
    MOV  DH, 0
    MOV  DL, 20
    MOV  BL, COL_LGREEN
    CALL PutNameStr

    CALL UpdateScoreDisplay

    ; SEG 4: scores
    MOV  DH, 0
    MOV  DL, 30
    MOV  BL, COL_YELLOW
    MOV  AL, 'H'
    CALL PutChar13
    INC  DL
    MOV  AL, 'I'
    CALL PutChar13
    INC  DL
    MOV  AL, ':'
    CALL PutChar13
    INC  DL
    MOV  BL, COL_WHITE
    MOV  SI, OFFSET topScore
    CALL PutStr13

    MOV  DH, 1
    MOV  DL, 30
    MOV  BL, COL_CYAN
    MOV  AL, 'S'
    CALL PutChar13
    INC  DL
    MOV  AL, 'C'
    CALL PutChar13
    INC  DL
    MOV  AL, ':'
    CALL PutChar13
    INC  DL
    MOV  BL, COL_WHITE
    MOV  SI, OFFSET scoreBuf
    CALL PutStr13

    ; Play field border
    MOV  AL, COL_BLUE
    MOV  CX, 0
    MOV  DX, 15
    MOV  SI, 320
    MOV  DI, 1
    CALL FillRect
    MOV  AL, COL_LMAG
    MOV  CX, 0
    MOV  DX, 16
    MOV  SI, 320
    MOV  DI, 184
    CALL DrawOutRect
    MOV  AL, COL_BLUE
    MOV  CX, 1
    MOV  DX, 17
    MOV  SI, 318
    MOV  DI, 182
    CALL DrawOutRect

    ; Scanlines: draw very dark (DGRAY) horizontal lines on every other row
    ; in play area y=17..199, every 4 rows to keep subtle
    PUSH AX
    PUSH BX
    PUSH CX
    PUSH DX
    PUSH SI
    PUSH DI
    MOV  DX, 17
    DGS_ScanLoop:
        CMP  DX, 197
        JGE  DGS_ScanDone
        MOV  AL, 00h          ; use color index 0 (black) is too dark; use 38h
        ; Use a very dark brown (color 56=38h in default DOS palette = dark)
        ; Actually use COL_DGRAY at half intensity: just draw 1px wide spans
        ; We'll draw a 1-pixel tall black line every 4 rows for subtle effect
        MOV  AL, COL_BLACK
        MOV  CX, 2
        MOV  SI, 316
        MOV  DI, 1
        CALL FillRect
        ADD  DX, 4
        JMP  DGS_ScanLoop
    DGS_ScanDone:
    POP  DI
    POP  SI
    POP  DX
    POP  CX
    POP  BX
    POP  AX

    ; Draw bricks from live grid
    CALL DrawLiveBricks

    ; Paddle
    MOV  AL, COL_LGRAY
    MOV  CX, paddleX
    MOV  DX, 185
    MOV  SI, paddleW
    MOV  DI, 5
    CALL FillRect
    MOV  AL, COL_WHITE
    MOV  CX, paddleX
    MOV  DX, 185
    MOV  SI, paddleW
    MOV  DI, 1
    CALL FillRect
    MOV  AL, COL_CYAN
    MOV  CX, paddleX
    MOV  DX, 185
    MOV  SI, paddleW
    MOV  DI, 5
    CALL DrawOutRect

    ; Ball
    MOV  AL, COL_WHITE
    MOV  CX, ballX
    MOV  DX, ballY
    MOV  SI, 4
    MOV  DI, 4
    CALL FillRect

    ; Danger line
    MOV  AL, COL_LRED
    MOV  CX, 2
    MOV  DX, 193
    MOV  SI, 316
    MOV  DI, 2
    CALL FillRect

    ; Footer hint
    MOV  DH, 24
    MOV  DL, 2
    MOV  BL, COL_WHITE
    MOV  SI, OFFSET s_ghint
    CALL PutStr13

    RestoreAll
    RET
DrawGameScreen ENDP

;============================================================
;  UpdateScoreDisplay
;============================================================
UpdateScoreDisplay PROC
    PUSH AX
    PUSH BX
    PUSH CX
    PUSH DX
    PUSH SI

    MOV  AX, score
    MOV  SI, OFFSET scoreBuf + 4
    MOV  CX, 5
    MOV  BX, 10

    USD_Loop:
        MOV  DX, 0
        DIV  BX
        ADD  DL, '0'
        MOV  [SI], DL
        DEC  SI
        LOOP USD_Loop

    POP  SI
    POP  DX
    POP  CX
    POP  BX
    POP  AX
    RET
UpdateScoreDisplay ENDP

;============================================================
;  UpdatePlayerScoreDisplay
;============================================================
UpdatePlayerScoreDisplay PROC
    PUSH AX
    PUSH BX
    PUSH CX
    PUSH DX
    PUSH SI

    MOV  AX, score
    MOV  SI, OFFSET playerScoreBuf + 4
    MOV  CX, 5
    MOV  BX, 10

    UPSD_Loop:
        MOV  DX, 0
        DIV  BX
        ADD  DL, '0'
        MOV  [SI], DL
        DEC  SI
        LOOP UPSD_Loop

    POP  SI
    POP  DX
    POP  CX
    POP  BX
    POP  AX
    RET
UpdatePlayerScoreDisplay ENDP

;============================================================
;  SCREEN 6 - LEADERBOARD
;============================================================
DrawLeaderboard PROC
    SaveAll

    CALL DrawDecoBackground

    MOV  AL, COL_LGRAY
    MOV  CX, 110
    MOV  DX, 3
    MOV  SI, 100
    MOV  DI, 12
    CALL FillRect
    MOV  AL, COL_YELLOW
    MOV  CX, 110
    MOV  DX, 3
    MOV  SI, 100
    MOV  DI, 12
    CALL DrawOutRect
    MOV  DH, 1
    MOV  DL, 15
    MOV  BL, COL_WHITE
    MOV  SI, OFFSET s_htitle
    CALL PutStr13

    MOV  AL, COL_YELLOW
    MOV  CX, 143
    MOV  DX, 16
    MOV  SI, 34
    MOV  DI, 4
    CALL FillRect
    MOV  AL, COL_BROWN
    MOV  CX, 148
    MOV  DX, 20
    MOV  SI, 24
    MOV  DI, 20
    CALL FillRect
    MOV  AL, COL_YELLOW
    MOV  CX, 148
    MOV  DX, 20
    MOV  SI, 24
    MOV  DI, 20
    CALL DrawOutRect
    MOV  AL, COL_YELLOW
    MOV  CX, 143
    MOV  DX, 40
    MOV  SI, 34
    MOV  DI, 4
    CALL FillRect
    MOV  AL, COL_YELLOW
    MOV  CX, 154
    MOV  DX, 44
    MOV  SI, 12
    MOV  DI, 7
    CALL FillRect
    MOV  AL, COL_YELLOW
    MOV  CX, 146
    MOV  DX, 51
    MOV  SI, 28
    MOV  DI, 4
    CALL FillRect
    MOV  AL, COL_WHITE
    MOV  CX, 158
    MOV  DX, 25
    MOV  SI, 4
    MOV  DI, 4
    CALL FillRect

    MOV  AL, COL_BLUE
    MOV  CX, 20
    MOV  DX, 56
    MOV  SI, 280
    MOV  DI, 126
    CALL DrawOutRect
    MOV  AL, COL_CYAN
    MOV  CX, 21
    MOV  DX, 57
    MOV  SI, 278
    MOV  DI, 124
    CALL DrawOutRect

    MOV  AL, COL_BLUE
    MOV  CX, 22
    MOV  DX, 58
    MOV  SI, 276
    MOV  DI, 14
    CALL FillRect
    MOV  DH, 8
    MOV  DL, 4
    MOV  BL, COL_YELLOW
    MOV  SI, OFFSET s_hhead1
    CALL PutStr13
    MOV  DH, 8
    MOV  DL, 11
    MOV  BL, COL_YELLOW
    MOV  SI, OFFSET s_hhead2
    CALL PutStr13
    MOV  DH, 8
    MOV  DL, 32
    MOV  BL, COL_YELLOW
    MOV  SI, OFFSET s_hhead3
    CALL PutStr13

    MOV  AL, COL_BLUE
    MOV  CX, 22
    MOV  DX, 74
    MOV  SI, 276
    MOV  DI, 14
    CALL FillRect
    MOV  DH, 10
    MOV  DL, 4
    MOV  BL, COL_YELLOW
    MOV  SI, OFFSET s_hr1
    CALL PutStr13
    MOV  DH, 10
    MOV  DL, 11
    MOV  BL, COL_YELLOW
    MOV  SI, OFFSET hs1Name
    CALL PutStr13
    MOV  DH, 10
    MOV  DL, 32
    MOV  BL, COL_YELLOW
    MOV  SI, OFFSET hs1Score
    CALL PutStr13

    MOV  AL, COL_DGRAY
    MOV  CX, 22
    MOV  DX, 90
    MOV  SI, 276
    MOV  DI, 14
    CALL FillRect
    MOV  DH, 12
    MOV  DL, 4
    MOV  BL, COL_LGRAY
    MOV  SI, OFFSET s_hr2
    CALL PutStr13
    MOV  DH, 12
    MOV  DL, 11
    MOV  BL, COL_LGRAY
    MOV  SI, OFFSET hs2Name
    CALL PutStr13
    MOV  DH, 12
    MOV  DL, 32
    MOV  BL, COL_LGRAY
    MOV  SI, OFFSET hs2Score
    CALL PutStr13

    MOV  AL, COL_BROWN
    MOV  CX, 22
    MOV  DX, 106
    MOV  SI, 276
    MOV  DI, 14
    CALL FillRect
    MOV  DH, 14
    MOV  DL, 4
    MOV  BL, COL_LRED
    MOV  SI, OFFSET s_hr3
    CALL PutStr13
    MOV  DH, 14
    MOV  DL, 11
    MOV  BL, COL_WHITE
    MOV  SI, OFFSET hs3Name
    CALL PutStr13
    MOV  DH, 14
    MOV  DL, 32
    MOV  BL, COL_LRED
    MOV  SI, OFFSET hs3Score
    CALL PutStr13

    MOV  AL, COL_DGRAY
    MOV  CX, 22
    MOV  DX, 122
    MOV  SI, 276
    MOV  DI, 14
    CALL FillRect
    MOV  DH, 16
    MOV  DL, 4
    MOV  BL, COL_CYAN
    MOV  SI, OFFSET s_hr4
    CALL PutStr13
    MOV  DH, 16
    MOV  DL, 11
    MOV  BL, COL_WHITE
    MOV  SI, OFFSET hs4Name
    CALL PutStr13
    MOV  DH, 16
    MOV  DL, 32
    MOV  BL, COL_CYAN
    MOV  SI, OFFSET hs4Score
    CALL PutStr13

    MOV  AL, COL_DGRAY
    MOV  CX, 22
    MOV  DX, 138
    MOV  SI, 276
    MOV  DI, 14
    CALL FillRect
    MOV  DH, 18
    MOV  DL, 4
    MOV  BL, COL_LGREEN
    MOV  SI, OFFSET s_hr5
    CALL PutStr13
    MOV  DH, 18
    MOV  DL, 11
    MOV  BL, COL_WHITE
    MOV  SI, OFFSET hs5Name
    CALL PutStr13
    MOV  DH, 18
    MOV  DL, 32
    MOV  BL, COL_LGREEN
    MOV  SI, OFFSET hs5Score
    CALL PutStr13

    CALL UpdatePlayerScoreDisplay

    MOV  AL, COL_LMAG
    MOV  CX, 22
    MOV  DX, 154
    MOV  SI, 276
    MOV  DI, 14
    CALL FillRect
    MOV  AL, COL_WHITE
    MOV  CX, 22
    MOV  DX, 154
    MOV  SI, 276
    MOV  DI, 14
    CALL DrawOutRect

    MOV  DH, 20
    MOV  DL, 4
    MOV  BL, COL_YELLOW
    MOV  SI, OFFSET s_hrP
    CALL PutStr13
    MOV  DH, 20
    MOV  DL, 11
    MOV  BL, COL_YELLOW
    CALL PutNameStr
    MOV  DH, 20
    MOV  DL, 32
    MOV  BL, COL_YELLOW
    MOV  SI, OFFSET playerScoreBuf
    CALL PutStr13

    MOV  DH, 22
    MOV  DL, 5
    MOV  BL, COL_YELLOW
    MOV  SI, OFFSET s_hteaser
    CALL PutStr13

    MOV  AL, COL_DGRAY
    MOV  CX, 55
    MOV  DX, 183
    MOV  SI, 210
    MOV  DI, 12
    CALL FillRect
    MOV  AL, COL_YELLOW
    MOV  CX, 55
    MOV  DX, 183
    MOV  SI, 210
    MOV  DI, 12
    CALL DrawOutRect
    MOV  DH, 24
    MOV  DL, 9
    MOV  BL, COL_WHITE
    MOV  SI, OFFSET s_hback
    CALL PutStr13

    RestoreAll
    RET
DrawLeaderboard ENDP

;============================================================
;  LeaderWait
;============================================================
LeaderWait PROC
    LW_Loop:
        MOV  AH, 00h
        INT  16h
        CMP  AH, SC_ESC
        JE   LW_Done
        CMP  AH, SC_ENTER
        JNE  LW_Loop
    LW_Done:
        RET
LeaderWait ENDP

;============================================================
;  SetLevelParams - Configure speed/delay/colors for current level
;  Reads 'level' variable, sets ballDX/ballDY/delayCount/rowColors
;============================================================
SetLevelParams PROC
    PUSH AX
    PUSH BX
    PUSH CX
    PUSH DX                        ; FIX: save DX - MUL clobbers it
    PUSH SI
    PUSH DI

    ; Get level index (0-based)
    MOV  AL, level
    DEC  AL
    MOV  AH, 0
    MOV  BX, AX

    ; Set delay count from table (BX = 0,1,2)
    SHL  BX, 1                    ; word index
    MOV  AX, delayTable[BX]
    MOV  delayCount, AX

    ; Set ball speed from table
    MOV  AX, ballSpeedTable[BX]
    MOV  ballSpeed, AX

    ; Apply speed: ballDX = speed, ballDY = -speed (NEG)
    MOV  ballDX, AX
    MOV  CX, AX
    NEG  CX
    MOV  ballDY, CX

    ; Copy row colors for this level
    ; Need byte-offset = (level-1) * 7
    MOV  AL, level
    DEC  AL
    MOV  AH, 0
    MOV  BX, 7
    MUL  BX                       ; AX = (level-1)*7, DX clobbered (DX saved above)

    ; Select color table pointer
    CMP  level, 1
    JNE  SLP_Chk2
    MOV  SI, OFFSET rowColorsL1
    JMP  SLP_CopyColors
    SLP_Chk2:
    CMP  level, 2
    JNE  SLP_Lvl3
    MOV  SI, OFFSET rowColorsL2
    JMP  SLP_CopyColors
    SLP_Lvl3:
    MOV  SI, OFFSET rowColorsL3

    SLP_CopyColors:
    MOV  DI, OFFSET rowColors
    MOV  CX, 7
    SLP_ColorLoop:
        MOV  AL, [SI]
        MOV  [DI], AL
        INC  SI
        INC  DI
        LOOP SLP_ColorLoop

    POP  DI
    POP  SI
    POP  DX                        ; FIX: restore DX
    POP  CX
    POP  BX
    POP  AX
    RET
SetLevelParams ENDP

;============================================================
;  LoadLevelGrid - Copy level-specific brick layout to brickGrid
;============================================================
LoadLevelGrid PROC
    PUSH AX
    PUSH CX
    PUSH SI
    PUSH DI

    CMP  level, 1
    JNE  LLG_Chk2
    MOV  SI, OFFSET lvl1Grid
    JMP  LLG_Copy
    LLG_Chk2:
    CMP  level, 2
    JNE  LLG_Lvl3
    MOV  SI, OFFSET lvl2Grid
    JMP  LLG_Copy
    LLG_Lvl3:
    MOV  SI, OFFSET lvl3Grid

    LLG_Copy:
    MOV  DI, OFFSET brickGrid
    MOV  CX, 70
    LLG_Loop:
        MOV  AL, [SI]
        MOV  [DI], AL
        INC  SI
        INC  DI
        LOOP LLG_Loop

    POP  DI
    POP  SI
    POP  CX
    POP  AX
    RET
LoadLevelGrid ENDP

;============================================================
;  DrawLevelTransition - Show "LEVEL COMPLETE!" and next level info
;  Called between levels before drawing new game screen
;============================================================
DrawLevelTransition PROC
    SaveAll

    ; Animate: flash screen white briefly (3 flashes)
    MOV  CX, 3
    DLT_Flash:
        PUSH CX
        MOV  AL, COL_WHITE
        CALL ClearScreen13
        ; Short wait
        PUSH CX
        MOV  CX, 6000
        DLT_W1: LOOP DLT_W1
        POP  CX
        MOV  AL, COL_BLACK
        CALL ClearScreen13
        PUSH CX
        MOV  CX, 6000
        DLT_W2: LOOP DLT_W2
        POP  CX
        POP  CX
        LOOP DLT_Flash

    ; Draw black background then sprinkle star particles
    MOV  AL, COL_BLACK
    CALL ClearScreen13

    ; Star/particle burst: 60 random bright dots across screen
    PUSH AX
    PUSH BX
    PUSH CX
    PUSH DX
    PUSH SI
    PUSH DI
    MOV  BX, 60
    DLT_StarLoop:
        CALL RandNext
        MOV  AH, 0
        MOV  CX, AX
        AND  CX, 01FFh
        CALL RandNext
        MOV  AH, 0
        MOV  DX, AX
        AND  DX, 00C7h
        CALL RandNext
        AND  AL, 0Fh
        CMP  AL, 0
        JNE  DLT_SNoBlk
        MOV  AL, COL_WHITE
        DLT_SNoBlk:
        CMP  CX, 318
        JLE  DLT_SXOk
        MOV  CX, 160
        DLT_SXOk:
        CMP  DX, 198
        JLE  DLT_SYOk
        MOV  DX, 100
        DLT_SYOk:
        MOV  SI, 2
        MOV  DI, 2
        PUSH BX
        CALL FillRect
        POP  BX
        DEC  BX
        JNZ  DLT_StarLoop
    POP  DI
    POP  SI
    POP  DX
    POP  CX
    POP  BX
    POP  AX

    ; Gradient-like border effect (nested colored rectangles)
    MOV  AL, COL_LMAG
    MOV  CX, 0
    MOV  DX, 0
    MOV  SI, 320
    MOV  DI, 200
    CALL DrawOutRect
    MOV  AL, COL_CYAN
    MOV  CX, 2
    MOV  DX, 2
    MOV  SI, 316
    MOV  DI, 196
    CALL DrawOutRect
    MOV  AL, COL_YELLOW
    MOV  CX, 4
    MOV  DX, 4
    MOV  SI, 312
    MOV  DI, 192
    CALL DrawOutRect

    ; Center panel (dark blue)
    MOV  AL, COL_BLUE
    MOV  CX, 55
    MOV  DX, 55
    MOV  SI, 210
    MOV  DI, 100
    CALL FillRect
    MOV  AL, COL_LBLUE
    MOV  CX, 55
    MOV  DX, 55
    MOV  SI, 210
    MOV  DI, 100
    CALL DrawOutRect
    MOV  AL, COL_WHITE
    MOV  CX, 57
    MOV  DX, 57
    MOV  SI, 206
    MOV  DI, 96
    CALL DrawOutRect

    ; "LEVEL COMPLETE!" text
    MOV  DH, 8
    MOV  DL, 12
    MOV  BL, COL_YELLOW
    MOV  SI, OFFSET s_lvlClr
    CALL PutStr13

    ; "GET READY FOR" text
    MOV  DH, 10
    MOV  DL, 14
    MOV  BL, COL_WHITE
    MOV  SI, OFFSET s_lvlNxt
    CALL PutStr13

    ; Show level number and info (level is already incremented by caller)
    CMP  level, 2
    JNE  DLT_Chk3

    MOV  DH, 11
    MOV  DL, 17
    MOV  BL, COL_LRED
    MOV  SI, OFFSET s_lvl2
    CALL PutStr13

    MOV  DH, 12
    MOV  DL, 13
    MOV  BL, COL_CYAN
    MOV  SI, OFFSET s_lvlSub2
    CALL PutStr13

    MOV  DH, 13
    MOV  DL, 14
    MOV  BL, COL_LGREEN
    MOV  SI, OFFSET s_spd2
    CALL PutStr13
    JMP  DLT_ShowCont

    DLT_Chk3:
    CMP  level, 3
    JNE  DLT_ShowCont

    MOV  DH, 11
    MOV  DL, 17
    MOV  BL, COL_LRED
    MOV  SI, OFFSET s_lvl3
    CALL PutStr13

    MOV  DH, 12
    MOV  DL, 13
    MOV  BL, COL_CYAN
    MOV  SI, OFFSET s_lvlSub3
    CALL PutStr13

    MOV  DH, 13
    MOV  DL, 16
    MOV  BL, COL_LRED
    MOV  SI, OFFSET s_spd3
    CALL PutStr13

    DLT_ShowCont:
    ; Blinking "PRESS ANY KEY" (draw 3x with delay)
    MOV  CX, 3
    DLT_Blink:
        PUSH CX
        MOV  DH, 17
        MOV  DL, 15
        MOV  BL, COL_YELLOW
        MOV  SI, OFFSET s_lvlCont
        CALL PutStr13
        PUSH CX
        MOV  CX, 15000
        DLT_W3: LOOP DLT_W3
        POP  CX
        ; Erase text
        MOV  AL, COL_BLACK
        MOV  CX, 55
        MOV  DX, 133
        MOV  SI, 150
        MOV  DI, 9
        CALL FillRect
        PUSH CX
        MOV  CX, 8000
        DLT_W4: LOOP DLT_W4
        POP  CX
        POP  CX
        LOOP DLT_Blink

    ; Show text permanently and wait
    MOV  DH, 17
    MOV  DL, 15
    MOV  BL, COL_YELLOW
    MOV  SI, OFFSET s_lvlCont
    CALL PutStr13
    CALL WaitAnyKey

    RestoreAll
    RET
DrawLevelTransition ENDP

;============================================================
;  InitGame - Initialize game variables for new game
;============================================================
InitGame PROC
    MOV  ballX, 160
    MOV  ballY, 100
    MOV  ballDX, 1
    MOV  ballDY, 0FFFFh    ; -1 (upward); speed set by SetLevelParams below
    MOV  paddleX, 136
    MOV  paddleW, 48
    MOV  lives, 3
    MOV  score, 0
    MOV  level, 1
    MOV  gameOver, 0
    MOV  gameWon, 0

    ; Init new trail/pause variables
    MOV  oldBallX, 160
    MOV  oldBallY, 100
    MOV  oldPaddleX, 136
    MOV  oldPaddleW, 48
    MOV  gamePaused, 0

    ; Reset powerup state
    MOV  puActive, 0
    MOV  puEffect, 0
    MOV  puTimer, 0
    MOV  ballSpeedMod, 0
    MOV  wideActive, 0
    MOV  savedSpeed, 2
    MOV  savedPadW, 48

    ; Reset visual effect state
    MOV  flashActive, 0
    MOV  flashTimer, 0
    MOV  paddleGlow, 0
    MOV  trailHead, 0
    MOV  trailX[0], 0
    MOV  trailX[2], 0
    MOV  trailX[4], 0
    MOV  trailY[0], 0
    MOV  trailY[2], 0
    MOV  trailY[4], 0

    ; Reset new enhanced effect state
    MOV  rainbowTimer, 0
    MOV  rainbowIdx, 0
    MOV  scoreFlash, 0
    MOV  heartPulse, 0
    MOV  ballColorState, 0
    MOV  hudColorTick, 0
    MOV  hudColorIdx, 0
    MOV  dangerGlow, 0
    MOV  trailX4, 0
    MOV  trailY4, 0
    MOV  puSpinIdx, 0
    MOV  puSpinTick, 0
    MOV  starTick, 0

    ; Set level 1 params and load grid
    CALL SetLevelParams
    CALL LoadLevelGrid
    RET
InitGame ENDP

;============================================================
;  SaveBg - Save 8x8 pixels from VGA screen into bgBuffer
;  Input: CX=X, DX=Y  (top-left corner of area to save)
;  Saves pixel data from ES:A000h (VGA segment already in ES)
;  Also records bgSavedX/bgSavedY for RestoreBg to use
;============================================================
SaveBg PROC
    PUSH AX
    PUSH BX
    PUSH CX
    PUSH DX
    PUSH SI
    PUSH DI
    PUSH ES

    ; Record where we saved from
    MOV  bgSavedX, CX
    MOV  bgSavedY, DX

    ; Point ES to VGA segment
    MOV  AX, 0A000h
    MOV  ES, AX

    ; DI = index into bgBuffer
    MOV  DI, OFFSET bgBuffer

    ; Loop 8 rows
    MOV  BX, 8           ; row counter
    SBG_RowLoop:
        ; SI = screen offset for this row = DX*320 + CX
        PUSH AX
        MOV  AX, DX
        MOV  SI, 320
        MUL  SI
        ADD  AX, CX
        MOV  SI, AX
        POP  AX

        ; Copy 8 pixels from ES:[SI] into DS:[DI]
        PUSH CX
        MOV  CX, 8
        SBG_ColLoop:
            MOV  AL, ES:[SI]
            MOV  [DI], AL
            INC  SI
            INC  DI
            LOOP SBG_ColLoop
        POP  CX

        INC  DX           ; next row
        DEC  BX
        JNZ  SBG_RowLoop

    POP  ES
    POP  DI
    POP  SI
    POP  DX
    POP  CX
    POP  BX
    POP  AX
    RET
SaveBg ENDP

;============================================================
;  RestoreBg - Restore 8x8 pixels from bgBuffer back to VGA
;  Uses bgSavedX/bgSavedY as destination coordinates
;============================================================
RestoreBg PROC
    PUSH AX
    PUSH BX
    PUSH CX
    PUSH DX
    PUSH SI
    PUSH DI
    PUSH ES

    ; Point ES to VGA segment
    MOV  AX, 0A000h
    MOV  ES, AX

    ; Load saved position
    MOV  CX, bgSavedX
    MOV  DX, bgSavedY

    ; SI = index into bgBuffer
    MOV  SI, OFFSET bgBuffer

    ; Loop 8 rows
    MOV  BX, 8           ; row counter
    RBG_RowLoop:
        ; DI = screen offset = DX*320 + CX
        PUSH AX
        MOV  AX, DX
        MOV  DI, 320
        MUL  DI
        ADD  AX, CX
        MOV  DI, AX
        POP  AX

        ; Copy 8 pixels from DS:[SI] into ES:[DI]
        PUSH CX
        MOV  CX, 8
        RBG_ColLoop:
            MOV  AL, [SI]
            MOV  ES:[DI], AL
            INC  SI
            INC  DI
            LOOP RBG_ColLoop
        POP  CX

        INC  DX           ; next row
        DEC  BX
        JNZ  RBG_RowLoop

    POP  ES
    POP  DI
    POP  SI
    POP  DX
    POP  CX
    POP  BX
    POP  AX
    RET
RestoreBg ENDP

;============================================================
;  EraseBall - Erase ball at previous pos, then restore any
;  brick pixels that were under the ball's old position.
;  This prevents white/colored brick areas going black.
;============================================================
EraseBall PROC
    PUSH AX
    PUSH BX
    PUSH CX
    PUSH DX
    PUSH SI
    PUSH DI
    PUSH BP

    ; First black out old ball position
    MOV  AL, COL_BLACK
    MOV  CX, oldBallX
    MOV  DX, oldBallY
    MOV  SI, 4
    MOV  DI, 4
    CALL FRect

    ; Now check all 70 bricks: if alive brick overlaps old ball area, redraw it
    MOV  BP, 0
    EB_BrickLoop:
        CMP  BP, 70
        JGE  EB_Done

        MOV  BX, OFFSET brickGrid
        ADD  BX, BP
        MOV  AL, [BX]
        CMP  AL, 0
        JE   EB_Next

        ; Get brick pixel coords
        MOV  AX, BP
        CALL GetBrickXY     ; CX=brickX DX=brickY

        ; Check X overlap: brickX < oldBallX+4  AND  brickX+30 > oldBallX
        MOV  AX, oldBallX
        ADD  AX, 4
        CMP  CX, AX
        JGE  EB_Next

        MOV  AX, CX
        ADD  AX, 30
        CMP  AX, oldBallX
        JLE  EB_Next

        ; Check Y overlap: brickY < oldBallY+4  AND  brickY+14 > oldBallY
        MOV  AX, oldBallY
        ADD  AX, 4
        CMP  DX, AX
        JGE  EB_Next

        MOV  AX, DX
        ADD  AX, 14
        CMP  AX, oldBallY
        JLE  EB_Next

        ; Overlapping alive brick — redraw it
        PUSH BP
        PUSH CX
        PUSH DX
        MOV  AX, BP
        MOV  AH, 0
        MOV  BL, 10
        DIV  BL
        MOV  BH, 0
        MOV  BL, AL
        MOV  AL, rowColors[BX]
        POP  DX
        POP  CX
        CALL DrawBrick
        POP  BP

    EB_Next:
        INC  BP
        JMP  EB_BrickLoop

    EB_Done:
    POP  BP
    POP  DI
    POP  SI
    POP  DX
    POP  CX
    POP  BX
    POP  AX
    RET
EraseBall ENDP

;============================================================
;  DrawBallPos - Draw ball with color based on ballColorState
;  0=white, 1=red/orange (fast), 2=cyan/blue (slow)
;============================================================
DrawBallPos PROC
    PUSH AX
    PUSH CX
    PUSH DX
    PUSH SI
    PUSH DI
    ; Choose ball color
    MOV  AL, COL_WHITE
    CMP  ballColorState, 1
    JNE  DBP_ChkSlow
    MOV  AL, COL_LRED       ; fast = red
    JMP  DBP_Draw
    DBP_ChkSlow:
    CMP  ballColorState, 2
    JNE  DBP_Draw
    MOV  AL, COL_LCYAN      ; slow = cyan
    DBP_Draw:
    MOV  CX, ballX
    MOV  DX, ballY
    MOV  SI, 4
    MOV  DI, 4
    CALL FRect
    POP  DI
    POP  SI
    POP  DX
    POP  CX
    POP  AX
    RET
DrawBallPos ENDP

;============================================================
;  ErasePaddle - Erase paddle at its PREVIOUS position (oldPaddleX)
;  This prevents paddle ghost trail when moving left/right.
;============================================================
ErasePaddle PROC
    PUSH AX
    PUSH BX
    PUSH CX
    PUSH DX
    PUSH SI
    PUSH DI
    MOV  AL, COL_BLACK
    MOV  CX, oldPaddleX
    CMP  CX, 0
    JE   EP_NoDec
    DEC  CX               ; start 1 pixel left (guard: only if CX>0)
    EP_NoDec:
    MOV  DX, 184          ; start 1 row up to cover wide outer border
    MOV  BX, oldPaddleW
    ADD  BX, 2            ; add 2 to width to cover wide outer border on both sides
    MOV  SI, BX
    MOV  DI, 7            ; 7 rows tall to cover wide outer border
    CALL FillRect
    POP  DI
    POP  SI
    POP  DX
    POP  CX
    POP  BX
    POP  AX
    RET
ErasePaddle ENDP

;============================================================
;  DrawPaddlePos - Draw paddle with color effects
;============================================================
DrawPaddlePos PROC
    PUSH AX
    PUSH BX
    PUSH CX
    PUSH DX
    PUSH SI
    PUSH DI

    ; Paddle body color: yellow+gold when wide, lgray otherwise
    MOV  AL, COL_LGRAY
    CMP  wideActive, 1
    JNE  DPP_ChkRainbow
    MOV  AL, COL_YELLOW     ; gold when wide
    DPP_ChkRainbow:
    ; Rainbow shimmer override body color if active
    CMP  rainbowTimer, 0
    JE   DPP_Normal
    ; Pick rainbow color from cycle
    MOV  BL, rainbowIdx
    AND  BL, 07h            ; 0..7
    CMP  BL, 0
    JE   DPP_RC0
    CMP  BL, 1
    JE   DPP_RC1
    CMP  BL, 2
    JE   DPP_RC2
    CMP  BL, 3
    JE   DPP_RC3
    CMP  BL, 4
    JE   DPP_RC4
    CMP  BL, 5
    JE   DPP_RC5
    CMP  BL, 6
    JE   DPP_RC6
    MOV  AL, COL_LMAG
    JMP  DPP_Normal
    DPP_RC0: MOV  AL, COL_LRED
    JMP  DPP_Normal
    DPP_RC1: MOV  AL, COL_LGREEN
    JMP  DPP_Normal
    DPP_RC2: MOV  AL, COL_LBLUE
    JMP  DPP_Normal
    DPP_RC3: MOV  AL, COL_YELLOW
    JMP  DPP_Normal
    DPP_RC4: MOV  AL, COL_LCYAN
    JMP  DPP_Normal
    DPP_RC5: MOV  AL, COL_LRED
    JMP  DPP_Normal
    DPP_RC6: MOV  AL, COL_LGREEN
    DPP_Normal:
    MOV  CX, paddleX
    MOV  DX, 185
    MOV  SI, paddleW
    MOV  DI, 5
    CALL FillRect
    ; Top highlight line
    MOV  AL, COL_WHITE
    MOV  CX, paddleX
    MOV  DX, 185
    MOV  SI, paddleW
    MOV  DI, 1
    CALL FillRect
    ; Border: bright yellow when wide, otherwise cyan
    MOV  AL, COL_CYAN
    CMP  wideActive, 1
    JNE  DPP_Border
    MOV  AL, COL_YELLOW
    DPP_Border:
    MOV  CX, paddleX
    MOV  DX, 185
    MOV  SI, paddleW
    MOV  DI, 5
    CALL DrawOutRect
    ; If wide active: extra bright outer border for visibility
    CMP  wideActive, 1
    JNE  DPP_Done
    MOV  AL, COL_WHITE
    MOV  CX, paddleX
    CMP  CX, 0
    JE   DPP_NoDecCX
    DEC  CX
    DPP_NoDecCX:
    MOV  DX, 184
    MOV  AX, paddleW
    ADD  AX, 2
    MOV  SI, AX
    MOV  DI, 7
    PUSH AX
    MOV  AL, COL_WHITE
    CALL DrawOutRect
    POP  AX

    DPP_Done:
    ; Record the width we just drew so ErasePaddle can erase exactly this area
    MOV  AX, paddleW
    MOV  oldPaddleW, AX
    POP  DI
    POP  SI
    POP  DX
    POP  CX
    POP  BX
    POP  AX
    RET
DrawPaddlePos ENDP

;============================================================
;  DrawHUD - Redraw HUD bar
;============================================================
DrawHUD PROC
    PUSH AX
    PUSH BX
    PUSH CX
    PUSH DX
    PUSH SI
    PUSH DI

    MOV  AL, COL_BLACK
    MOV  CX, 0
    MOV  DX, 0
    MOV  SI, 320
    MOV  DI, 15
    CALL FillRect

    MOV  AL, COL_WHITE
    MOV  CX, 80
    MOV  DX, 0
    MOV  SI, 1
    MOV  DI, 15
    CALL FillRect
    MOV  AL, COL_WHITE
    MOV  CX, 160
    MOV  DX, 0
    MOV  SI, 1
    MOV  DI, 15
    CALL FillRect
    MOV  AL, COL_WHITE
    MOV  CX, 240
    MOV  DX, 0
    MOV  SI, 1
    MOV  DI, 15
    CALL FillRect

    ; LVL
    MOV  DH, 0
    MOV  DL, 0
    MOV  BL, COL_CYAN
    MOV  AL, 'L'
    CALL PutChar13
    INC  DL
    MOV  AL, 'V'
    CALL PutChar13
    INC  DL
    MOV  AL, 'L'
    CALL PutChar13
    INC  DL
    MOV  AL, ':'
    CALL PutChar13
    INC  DL
    MOV  BL, COL_YELLOW
    MOV  AL, level
    ADD  AL, '0'
    CALL PutChar13

    ; HP label
    MOV  DH, 0
    MOV  DL, 10
    MOV  BL, COL_LRED
    MOV  AL, 'H'
    CALL PutChar13
    INC  DL
    MOV  AL, 'P'
    CALL PutChar13
    INC  DL
    MOV  BL, COL_WHITE
    MOV  AL, ':'
    CALL PutChar13

    ; Erase all hearts
    MOV  AL, COL_BLACK
    MOV  CX, 104
    MOV  DX, 3
    MOV  SI, 34
    MOV  DI, 10
    CALL FillRect

    ; Draw hearts by lives count
    MOV  BL, lives
    CMP  BL, 1
    JL   DH_Skip1
    MOV  AL, COL_LRED
    MOV  CX, 104
    MOV  DX, 3
    MOV  SI, 8
    MOV  DI, 8
    CALL FillRect
    MOV  AL, COL_WHITE
    MOV  CX, 104
    MOV  DX, 3
    MOV  SI, 8
    MOV  DI, 8
    CALL DrawOutRect
    DH_Skip1:
    CMP  BL, 2
    JL   DH_Skip2
    MOV  AL, COL_LRED
    MOV  CX, 114
    MOV  DX, 3
    MOV  SI, 8
    MOV  DI, 8
    CALL FillRect
    MOV  AL, COL_WHITE
    MOV  CX, 114
    MOV  DX, 3
    MOV  SI, 8
    MOV  DI, 8
    CALL DrawOutRect
    DH_Skip2:
    CMP  BL, 3
    JL   DH_Skip3
    MOV  AL, COL_LRED
    MOV  CX, 124
    MOV  DX, 3
    MOV  SI, 8
    MOV  DI, 8
    CALL FillRect
    MOV  AL, COL_WHITE
    MOV  CX, 124
    MOV  DX, 3
    MOV  SI, 8
    MOV  DI, 8
    CALL DrawOutRect
    DH_Skip3:

    ; Name
    MOV  DH, 0
    MOV  DL, 20
    MOV  BL, COL_LGREEN
    CALL PutNameStr

    ; Scores
    CALL UpdateScoreDisplay
    MOV  DH, 0
    MOV  DL, 30
    MOV  BL, COL_YELLOW
    MOV  AL, 'H'
    CALL PutChar13
    INC  DL
    MOV  AL, 'I'
    CALL PutChar13
    INC  DL
    MOV  AL, ':'
    CALL PutChar13
    INC  DL
    MOV  BL, COL_WHITE
    MOV  SI, OFFSET topScore
    CALL PutStr13

    MOV  DH, 1
    MOV  DL, 30
    MOV  BL, COL_CYAN
    MOV  AL, 'S'
    CALL PutChar13
    INC  DL
    MOV  AL, 'C'
    CALL PutChar13
    INC  DL
    MOV  AL, ':'
    CALL PutChar13
    INC  DL
    MOV  BL, COL_WHITE
    MOV  SI, OFFSET scoreBuf
    CALL PutStr13

    POP  DI
    POP  SI
    POP  DX
    POP  CX
    POP  BX
    POP  AX
    RET
DrawHUD ENDP

;============================================================
;  GetBrickXY - Get brick pixel position from grid index
;  Input: AX=brick index (0..69)
;  Output: CX=brickX, DX=brickY
;  index = row*10 + col
;  DIV 10: AL=row(0..6), AH=col(0..9)
;  brickY = row*15 + 20   (rows at y=20,35,50,65,80,95,110)
;  brickX = col*32 + 2    (cols at x=2,34,66,..,290)
;============================================================
GetBrickXY PROC
    PUSH AX
    PUSH BX
    MOV  AH, 0
    MOV  BL, 10
    DIV  BL              ; AL=row, AH=col
    MOV  DX, 0
    MOV  DL, AL          ; DL = row
    MOV  CX, 0
    MOV  CL, AH          ; CL = col

    ; brickY = row * 15 + 20
    MOV  AX, DX
    MOV  BX, 15
    MUL  BX              ; DX:AX = row*15  (DX clobbered - save CX first)
    ADD  AX, 20
    MOV  DX, AX          ; DX = brickY

    ; brickX = col * 32 + 2
    PUSH DX
    MOV  AX, CX
    MOV  BX, 32
    MUL  BX              ; AX = col*32 (DX clobbered but we saved it)
    ADD  AX, 2
    MOV  CX, AX          ; CX = brickX
    POP  DX              ; DX = brickY

    POP  BX
    POP  AX
    RET
GetBrickXY ENDP

;============================================================
;  RandNext - Generate pseudo-random byte in AL
;  Uses LCG: seed = seed * 6703 + 1
;  Output: AL = random byte (0..255)
;============================================================
RandNext PROC
    PUSH BX
    PUSH DX
    MOV  AX, randSeed
    MOV  BX, 6703h
    MUL  BX                   ; DX:AX = seed * 6703h
    ADD  AX, 1
    MOV  randSeed, AX
    ; XOR high and low byte for better distribution
    MOV  AH, DL
    XOR  AL, AH
    POP  DX
    POP  BX
    RET
RandNext ENDP

;============================================================
;  TrySpawnPowerup - Maybe spawn powerup when brick breaks
;  Input: CX=brickX, DX=brickY (brick that was hit)
;  Spawns with ~1-in-5 chance if no powerup currently active
;============================================================
TrySpawnPowerup PROC
    PUSH AX
    PUSH BX

    ; Only one powerup at a time
    CMP  puActive, 1
    JE   TSP_Done

    ; Random check: get random byte, check if < 51 (~20% chance)
    CALL RandNext
    CMP  AL, 51
    JGE  TSP_Done             ; >= 51 => no spawn

    ; Spawn powerup at brick center position
    MOV  AX, CX
    ADD  AX, 12               ; center X of brick (30/2 - 3)
    MOV  puX, AX
    MOV  AX, DX
    MOV  puY, AX

    ; Assign random type (0..3)
    CALL RandNext
    AND  AL, 03h              ; AL = 0..3
    MOV  puType, AL

    MOV  puActive, 1

    TSP_Done:
    POP  BX
    POP  AX
    RET
TrySpawnPowerup ENDP

;============================================================
;  ErasePowerup - Restore screen where powerup was
;  Same logic as GL_Unpause: DrawGameScreen + DrawPaddlePos + DrawBallPos
;============================================================
ErasePowerup PROC
    PUSH AX
    PUSH BX
    PUSH CX
    PUSH DX
    PUSH SI
    PUSH DI

    CMP  puActive, 1
    JNE  EPU_Done

    ; Black out the 8x8 area where powerup sprite was
    MOV  AL, COL_BLACK
    MOV  CX, puX
    MOV  DX, puY
    MOV  SI, 8
    MOV  DI, 8
    CALL FRect

    ; Redraw any brick that overlaps this 8x8 area
    ; (bricks occupy y=20..124, powerup falls through that zone)
    ; Loop all 70 bricks, redraw alive ones whose pixel rect overlaps puX/puY
    PUSH BP
    MOV  BP, 0              ; brick index

    EPU_BrickLoop:
        CMP  BP, 70
        JGE  EPU_BrickDone

        MOV  BX, OFFSET brickGrid
        ADD  BX, BP
        MOV  AL, [BX]
        CMP  AL, 0
        JE   EPU_BrickNext

        ; Get brick pixel coords into CX=bX, DX=bY
        MOV  AX, BP
        CALL GetBrickXY     ; CX=brickX, DX=brickY

        ; Check overlap: brickX < puX+8 AND brickX+30 > puX
        MOV  AX, puX
        ADD  AX, 8
        CMP  CX, AX
        JGE  EPU_BrickNext      ; brick left >= puX+8 → no overlap

        MOV  AX, CX
        ADD  AX, 30
        CMP  AX, puX
        JLE  EPU_BrickNext      ; brick right <= puX → no overlap

        ; Check overlap Y: brickY < puY+8 AND brickY+14 > puY
        MOV  AX, puY
        ADD  AX, 8
        CMP  DX, AX
        JGE  EPU_BrickNext

        MOV  AX, DX
        ADD  AX, 14
        CMP  AX, puY
        JLE  EPU_BrickNext

        ; Overlapping alive brick — redraw it
        PUSH BP
        MOV  AX, BP
        MOV  AH, 0
        MOV  BL, 10
        DIV  BL
        MOV  BH, 0
        MOV  BL, AL
        MOV  AL, rowColors[BX]
        POP  BP
        CALL DrawBrick

    EPU_BrickNext:
        INC  BP
        JMP  EPU_BrickLoop

    EPU_BrickDone:
        POP  BP

    EPU_Done:
    POP  DI
    POP  SI
    POP  DX
    POP  CX
    POP  BX
    POP  AX
    RET
ErasePowerup ENDP

;============================================================
;  DrawPowerup - Draw powerup sprite at puX, puY
;  FIRST saves background pixels (8x8) then draws sprite on top
;  Type 0=CYAN(slow), 1=RED(fast), 2=GREEN(life), 3=YELLOW(wide)
;============================================================
DrawPowerup PROC
    PUSH AX
    PUSH BX
    PUSH CX
    PUSH DX
    PUSH SI
    PUSH DI

    CMP  puActive, 1
    JNE  DPU_Done

    ; Select color by type
    MOV  BL, puType
    MOV  BH, 0
    CMP  BX, 0
    JNE  DPU_Chk1
    MOV  AL, COL_CYAN
    JMP  DPU_DrawBg
    DPU_Chk1:
    CMP  BX, 1
    JNE  DPU_Chk2
    MOV  AL, COL_LRED
    JMP  DPU_DrawBg
    DPU_Chk2:
    CMP  BX, 2
    JNE  DPU_Chk3
    MOV  AL, COL_LGREEN
    JMP  DPU_DrawBg
    DPU_Chk3:
    MOV  AL, COL_YELLOW       ; type 3 = yellow

    DPU_DrawBg:
    MOV  CX, puX
    MOV  DX, puY
    MOV  SI, 8
    MOV  DI, 8
    CALL FRect

    ; White border so it stands out
    MOV  AL, COL_WHITE
    MOV  CX, puX
    MOV  DX, puY
    MOV  SI, 8
    MOV  DI, 8
    CALL DrawOutRect

    ; Inner letter indicator (1 pixel dot pattern in dark)
    ; Just a 2x2 black dot in center to differentiate from ball
    MOV  AL, COL_BLACK
    MOV  CX, puX
    ADD  CX, 3
    MOV  DX, puY
    ADD  DX, 3
    MOV  SI, 2
    MOV  DI, 2
    CALL FRect

    DPU_Done:
    POP  DI
    POP  SI
    POP  DX
    POP  CX
    POP  BX
    POP  AX
    RET
DrawPowerup ENDP

;============================================================
;  MovePowerup - Move powerup downward and check paddle collision
;  Returns: ZF=1 if powerup was collected or went off screen
;============================================================
MovePowerup PROC
    PUSH AX
    PUSH BX
    PUSH CX
    PUSH DX

    CMP  puActive, 1
    JNE  MPU_NotActive

    ; Erase current position
    CALL ErasePowerup

    ; Move down by 2 pixels
    ADD  puY, 2

    ; Check if went off bottom
    MOV  AX, puY
    CMP  AX, 195
    JGE  MPU_OffBottom

    ; Check paddle collision
    ; puX in range [paddleX .. paddleX+paddleW] ?
    ; puY+8 >= 185 (paddle top) AND puY <= 190 (paddle bottom)?
    MOV  AX, puY
    ADD  AX, 8
    CMP  AX, 185
    JL   MPU_NoCatch

    MOV  AX, puY
    CMP  AX, 192
    JG   MPU_NoCatch

    ; Check X overlap
    MOV  AX, puX
    ADD  AX, 8
    CMP  AX, paddleX
    JLE  MPU_NoCatch

    MOV  AX, puX
    MOV  BX, paddleX
    ADD  BX, paddleW
    CMP  AX, BX
    JGE  MPU_NoCatch

    ; CAUGHT! Apply powerup effect
    ; Background already restored by ErasePowerup at top of this proc
    MOV  puActive, 0
    CALL ApplyPowerup

    ; Show brief notification
    CALL ShowPowerupMsg

    MOV  AX, 1
    CMP  AX, 1          ; ZF=0 (success: powerup applied)
    JMP  MPU_Done

    MPU_NoCatch:
    ; Redraw at new position
    CALL DrawPowerup

    MOV  AX, 0
    CMP  AX, 1          ; ZF=0 (still active, no event)
    JMP  MPU_Done

    MPU_OffBottom:
    ; Deactivate BEFORE erasing so ErasePowerup at last valid position is safe
    MOV  puActive, 0
    MOV  AX, 0
    CMP  AX, 1          ; ZF=0

    MPU_NotActive:
    MPU_Done:
    POP  DX
    POP  CX
    POP  BX
    POP  AX
    RET
MovePowerup ENDP

;============================================================
;  ApplyPowerup - Apply the effect of collected powerup
;  puType: 0=slow, 1=fast, 2=life, 3=wide
;============================================================
ApplyPowerup PROC
    PUSH AX
    PUSH BX

    MOV  BL, puType
    MOV  BH, 0
    CMP  BX, 0
    JNE  APU_Chk1

    ;--- Type 0: SLOW BALL ---
    ; Save current speed, set velocity to 1 (slow)
    MOV  AX, ballSpeed
    MOV  savedSpeed, AX
    ; FIX: slow to speed 1 but PRESERVE direction signs
    MOV  ballSpeed, 1
    MOV  BX, ballDX
    MOV  AX, 1
    CMP  BX, 0
    JGE  APU_Slow_DX_Pos
    NEG  AX
    APU_Slow_DX_Pos:
    MOV  ballDX, AX
    MOV  AX, 1
    MOV  BX, ballDY
    CMP  BX, 0
    JGE  APU_Slow_DY_Pos
    NEG  AX
    APU_Slow_DY_Pos:
    MOV  ballDY, AX
    MOV  ballSpeedMod, 1
    MOV  puEffect, 1
    MOV  puTimer, 800         ; ~800 frames of slow
    JMP  APU_Done

    APU_Chk1:
    CMP  BX, 1
    JNE  APU_Chk2

    ;--- Type 1: FAST BALL ---
    ; Save current speed, increase it (capped at 3)
    MOV  AX, ballSpeed
    MOV  savedSpeed, AX
    MOV  AX, ballSpeed
    ADD  AX, 2
    CMP  AX, 4
    JLE  APU_SpeedOK
    MOV  AX, 3
    APU_SpeedOK:
    MOV  ballSpeed, AX
    ; FIX: preserve current ballDX/ballDY sign when changing speed
    MOV  BX, ballDX
    CMP  BX, 0
    JGE  APU_DX_Pos
    NEG  AX
    APU_DX_Pos:
    MOV  ballDX, AX
    ; Set ballDY with correct sign
    MOV  AX, ballSpeed
    MOV  BX, ballDY
    CMP  BX, 0
    JGE  APU_DY_Pos
    NEG  AX
    APU_DY_Pos:
    MOV  ballDY, AX
    MOV  ballSpeedMod, 2
    MOV  puEffect, 1
    MOV  puTimer, 600
    JMP  APU_Done

    APU_Chk2:
    CMP  BX, 2
    JNE  APU_Chk3

    ;--- Type 2: EXTRA LIFE ---
    ; +1 life, MAX 3 (lives never exceed 3 in this game)
    MOV  AL, lives
    CMP  AL, 3             ; CHANGE: hard cap at 3, not 5
    JGE  APU_Done          ; already at max - powerup gives nothing
    INC  lives
    CALL DrawHUD
    JMP  APU_Done

    APU_Chk3:
    ;--- Type 3: WIDE PADDLE ---
    ; Save current width, expand paddle (max 80)
    MOV  AX, paddleW
    MOV  savedPadW, AX
    MOV  AX, paddleW
    ADD  AX, 24
    CMP  AX, 80
    JLE  APU_WidthOK
    MOV  AX, 80
    APU_WidthOK:
    ; Black rect at OLD position/size before changing width
    PUSH AX
    MOV  AL, COL_BLACK
    MOV  CX, paddleX
    MOV  DX, 184
    MOV  SI, paddleW
    MOV  DI, 6
    CALL FRect
    POP  AX
    MOV  paddleW, AX
    ; Clamp paddle so it doesn't go off right edge
    MOV  AX, paddleX
    ADD  AX, paddleW
    CMP  AX, 318
    JLE  APU_PaddleOK
    MOV  AX, 318
    SUB  AX, paddleW
    MOV  paddleX, AX
    APU_PaddleOK:
    MOV  wideActive, 1
    CALL DrawPaddlePos
    MOV  puEffect, 1
    MOV  puTimer, 700

    APU_Done:
    ; CHANGE: Award score for catching a powerup (type-based bonus)
    ; Slow=+150 (helpful but less risk), Fast=+200 (risky/skilled),
    ; ExtraLife=+500 (rare and valuable), Wide=+250 (helpful)
    PUSH AX
    PUSH BX
    MOV  BL, puType
    MOV  BH, 0
    CMP  BX, 0
    JNE  APU_ScoreChk1
    ADD  score, 150         ; Slow Ball bonus
    JMP  APU_ScoreAdd
    APU_ScoreChk1:
    CMP  BX, 1
    JNE  APU_ScoreChk2
    ADD  score, 200         ; Fast Ball bonus (reward for risk)
    JMP  APU_ScoreAdd
    APU_ScoreChk2:
    CMP  BX, 2
    JNE  APU_ScoreChk3
    ADD  score, 500         ; Extra Life bonus (most valuable)
    JMP  APU_ScoreAdd
    APU_ScoreChk3:
    ADD  score, 250         ; Wide Paddle bonus
    APU_ScoreAdd:
    MOV  scoreFlash, 4      ; flash score area yellow
    CALL DrawHUD            ; update score display immediately
    POP  BX
    POP  AX

    ; Play type-specific sound
    MOV  BL, puType
    MOV  BH, 0
    CMP  BX, 0
    JNE  APU_SndChk1
    ; Slow ball sound + set ball color to cyan
    MOV  ballColorState, 2
    CALL SoundSlowBall
    JMP  APU_SndDone
    APU_SndChk1:
    CMP  BX, 1
    JNE  APU_SndChk2
    ; Fast ball sound + set ball color to red
    MOV  ballColorState, 1
    CALL SoundFastBall
    JMP  APU_SndDone
    APU_SndChk2:
    CMP  BX, 3
    JNE  APU_SndOther
    ; Wide paddle sound
    CALL SoundWidePaddle
    JMP  APU_SndDone
    APU_SndOther:
    ; Extra life or fallback: generic powerup collect
    CALL SoundPowerup
    APU_SndDone:
    POP  BX
    POP  AX
    RET
ApplyPowerup ENDP

;============================================================
;  ShowPowerupMsg - Flash brief message about collected powerup
;============================================================
ShowPowerupMsg PROC
    ;----------------------------------------------------------
    ;  NON-BLOCKING: just record what to show and arm the timer.
    ;  The game loop calls TickPuMsg every frame to draw/erase
    ;  the label while gameplay continues uninterrupted.
    ;  ~180 frames at ~60 fps = ~3 seconds of visibility.
    ;----------------------------------------------------------
    PUSH AX
    MOV  AL, puType
    MOV  puMsgType, AL        ; remember which label
    MOV  puMsgActive, 1       ; mark label as active
    MOV  AX, 180              ; ~3 second countdown
    MOV  puMsgTimer, AX
    POP  AX

    ; Draw the label immediately so it appears at the moment of collection
    CALL DrawPuMsgLabel
    RET
ShowPowerupMsg ENDP

;============================================================
;  DrawPuMsgLabel - Render the powerup label banner
;  Called once to draw, and again after erasing to refresh.
;  Position: bottom strip of play field (y=158..169), centered.
;  Does NOT block - returns immediately.
;============================================================
DrawPuMsgLabel PROC
    PUSH AX
    PUSH BX
    PUSH CX
    PUSH DX
    PUSH SI
    PUSH DI

    ; Background bar - dark panel at bottom of play area
    ; Y=158..169 (12px tall), X=60..259 (200px wide, centered)
    MOV  AL, COL_BLACK
    MOV  CX, 60
    MOV  DX, 158
    MOV  SI, 200
    MOV  DI, 12
    CALL FillRect

    ; Colored border based on type
    MOV  BL, puMsgType
    MOV  BH, 0
    CMP  BX, 0
    JNE  DPML_Chk1
    MOV  AL, COL_CYAN
    JMP  DPML_Border
    DPML_Chk1:
    CMP  BX, 1
    JNE  DPML_Chk2
    MOV  AL, COL_LRED
    JMP  DPML_Border
    DPML_Chk2:
    CMP  BX, 2
    JNE  DPML_Chk3
    MOV  AL, COL_LGREEN
    JMP  DPML_Border
    DPML_Chk3:
    MOV  AL, COL_YELLOW

    DPML_Border:
    MOV  CX, 60
    MOV  DX, 158
    MOV  SI, 200
    MOV  DI, 12
    CALL DrawOutRect

    ; Second inner border (2px inset) for a bold frame look
    MOV  CX, 62
    MOV  DX, 160
    MOV  SI, 196
    MOV  DI, 8
    CALL DrawOutRect

    ; Now print the text label, centered in the banner
    ; Row 20 = y=160 in 8-px-per-row BIOS text
    MOV  BL, puMsgType
    MOV  BH, 0
    CMP  BX, 0
    JNE  DPML_TChk1
    MOV  BL, COL_CYAN
    MOV  SI, OFFSET s_puSlow   ; "SLOW BALL!"  (10 chars -> col 15)
    MOV  DH, 20
    MOV  DL, 15
    JMP  DPML_Print
    DPML_TChk1:
    CMP  BX, 1
    JNE  DPML_TChk2
    MOV  BL, COL_LRED
    MOV  SI, OFFSET s_puFast   ; "FAST BALL!"  (10 chars -> col 15)
    MOV  DH, 20
    MOV  DL, 15
    JMP  DPML_Print
    DPML_TChk2:
    CMP  BX, 2
    JNE  DPML_TChk3
    MOV  BL, COL_LGREEN
    MOV  SI, OFFSET s_puLife   ; "EXTRA LIFE!" (11 chars -> col 14)
    MOV  DH, 20
    MOV  DL, 14
    JMP  DPML_Print
    DPML_TChk3:
    MOV  BL, COL_YELLOW
    MOV  SI, OFFSET s_puWide   ; "WIDE PADDLE!" (12 chars -> col 14)
    MOV  DH, 20
    MOV  DL, 14

    DPML_Print:
    CALL PutStr13

    POP  DI
    POP  SI
    POP  DX
    POP  CX
    POP  BX
    POP  AX
    RET
DrawPuMsgLabel ENDP

;============================================================
;  ErasePuMsgLabel - Erase the powerup label banner area
;  FIX: just black out the strip (bricks don't reach y=158)
;============================================================
ErasePuMsgLabel PROC
    PUSH AX
    PUSH CX
    PUSH DX
    PUSH SI
    PUSH DI

    ; Black out the banner area (y=158..169 is below brick zone y<=124)
    MOV  AL, COL_BLACK
    MOV  CX, 60
    MOV  DX, 158
    MOV  SI, 200
    MOV  DI, 12
    CALL FRect

    POP  DI
    POP  SI
    POP  DX
    POP  CX
    POP  AX
    RET
ErasePuMsgLabel ENDP

;============================================================
;  TickPuMsg - Called every game frame from GameLoop
;  Manages the countdown and erases the label when expired.
;  No blocking - just decrements and acts.
;============================================================
TickPuMsg PROC
    PUSH AX

    CMP  puMsgActive, 1
    JNE  TPM_Done

    ; Decrement timer
    DEC  puMsgTimer
    MOV  AX, puMsgTimer
    CMP  AX, 0
    JG   TPM_StillOn

    ; Timer expired: erase label, mark inactive
    MOV  puMsgActive, 0
    CALL ErasePuMsgLabel
    JMP  TPM_Done

    TPM_StillOn:
    ; Label is still showing - redraw each frame so ball/bricks
    ; moving behind it do not corrupt the text
    CALL DrawPuMsgLabel

    TPM_Done:
    POP  AX
    RET
TickPuMsg ENDP

;============================================================
;  TickPowerupEffect - Decrement timer, restore on expiry
;  Called once per game frame
;============================================================
TickPowerupEffect PROC
    PUSH AX

    CMP  puEffect, 1
    JNE  TPE_Done

    ; Decrement timer
    DEC  puTimer
    MOV  AX, puTimer
    CMP  AX, 0
    JG   TPE_Done

    ; Timer expired - restore saved values
    MOV  puEffect, 0

    ; Restore speed if speed was modified
    CMP  ballSpeedMod, 0
    JE   TPE_ChkWide
    MOV  AX, savedSpeed
    MOV  ballSpeed, AX
    ; FIX: restore speed magnitude but PRESERVE the current direction sign
    ; Check current ballDX sign to set correct sign for restored speed
    MOV  BX, ballDX
    CMP  BX, 0
    JGE  TPE_DX_Pos
    NEG  AX               ; make negative if currently moving left
    TPE_DX_Pos:
    MOV  ballDX, AX
    ; Restore ballDY: preserve sign of current ballDY
    MOV  AX, savedSpeed
    MOV  BX, ballDY
    CMP  BX, 0
    JGE  TPE_DY_Pos
    NEG  AX               ; make negative if currently moving up
    TPE_DY_Pos:
    MOV  ballDY, AX
    MOV  ballSpeedMod, 0
    MOV  ballColorState, 0   ; restore ball to white

    TPE_ChkWide:
    ; Restore paddle width if was widened
    CMP  wideActive, 1
    JNE  TPE_Done
    ; Black rect at current (wide) position first
    MOV  AL, COL_BLACK
    MOV  CX, paddleX
    MOV  DX, 184
    MOV  SI, paddleW
    MOV  DI, 6
    CALL FRect
    MOV  AX, savedPadW
    MOV  paddleW, AX
    MOV  wideActive, 0
    CALL DrawPaddlePos

    TPE_Done:
    POP  AX
    RET
TickPowerupEffect ENDP

;============================================================
;  CheckBallBrickCollision - Check and handle ball-brick hits
;  Now also calls TrySpawnPowerup on brick break
;  FIX: Stops after first hit per frame to prevent
;  double-negation of ballDY which causes ball to tunnel.
;============================================================
CheckBallBrickCollision PROC
    PUSH AX
    PUSH BX
    PUSH CX
    PUSH DX
    PUSH SI
    PUSH DI

    MOV  SI, 0

    CBBC_Loop:
        CMP  SI, 70
        JGE  CBBC_Done

        MOV  BX, OFFSET brickGrid
        ADD  BX, SI
        MOV  AL, [BX]
        CMP  AL, 0
        JE   CBBC_Next

        MOV  AX, SI
        CALL GetBrickXY         ; CX=brickX, DX=brickY

        ; Check X overlap
        MOV  AX, CX
        ADD  AX, 30
        CMP  ballX, AX
        JGE  CBBC_Next

        MOV  AX, ballX
        ADD  AX, 4
        CMP  AX, CX
        JLE  CBBC_Next

        ; Check Y overlap
        MOV  AX, DX
        ADD  AX, 14
        CMP  ballY, AX
        JGE  CBBC_Next

        MOV  AX, ballY
        ADD  AX, 4
        CMP  AX, DX
        JLE  CBBC_Next

        ; HIT! Kill brick
        ; Save brick pixel pos for powerup spawn
        PUSH CX               ; save brickX
        PUSH DX               ; save brickY
        PUSH SI

        MOV  BX, OFFSET brickGrid
        ADD  BX, SI
        MOV  BYTE PTR [BX], 0

        ; Erase brick (draw black)
        MOV  AL, COL_BLACK
        MOV  SI, 30
        MOV  DI, 14
        CALL FRect

        POP  SI               ; restore brick index
        POP  DX               ; restore brickY (for powerup)
        POP  CX               ; restore brickX

        ; Sound + flash effect on brick break
        CALL SoundBrickBreak
        CALL TriggerFlash     ; CX=brickX, DX=brickY already set

        ; Try to spawn powerup at brick position
        CALL TrySpawnPowerup

        ; Reverse Y direction (only once per frame - FIX: jump to done)
        NEG  ballDY

        ; Score +100 per brick (more score = more tense later levels)
        ADD  score, 100
        MOV  scoreFlash, 4    ; arm score area yellow flash

        CALL DrawHUD

        JMP  CBBC_Done        ; FIX: exit after first hit - prevents double-negate

        CBBC_Next:
        INC  SI
        JMP  CBBC_Loop

    CBBC_Done:

    POP  DI
    POP  SI
    POP  DX
    POP  CX
    POP  BX
    POP  AX
    RET
CheckBallBrickCollision ENDP

;============================================================
;  CheckAllBricksCleared - Returns ZF=1 if all bricks dead
;============================================================
CheckAllBricksCleared PROC
    PUSH AX
    PUSH BX
    PUSH CX

    ; Scan all 70 bricks. If ANY brick has value=1 (alive), not cleared.
    ; Only return ZF=1 (cleared) when we finish the full loop with no alive brick.
    MOV  CX, 70
    MOV  BX, OFFSET brickGrid
    CABC_Loop:
        MOV  AL, [BX]
        CMP  AL, 1
        JE   CABC_NotDone   ; found an alive brick -> not cleared
        INC  BX
        LOOP CABC_Loop
    ; Completed full loop with no alive brick found -> all cleared
    ; Set ZF=1 by doing CMP AL,AL (AL=0 here after loop with no alive brick found)
    XOR  AL, AL             ; AL=0
    CMP  AL, 0              ; ZF=1  (cleared)
    JMP  CABC_End
    CABC_NotDone:
    ; Found alive brick -> not cleared; set ZF=0
    MOV  AL, 1
    CMP  AL, 0              ; ZF=0  (not cleared)
    CABC_End:

    POP  CX
    POP  BX
    POP  AX
    RET
CheckAllBricksCleared ENDP

;============================================================
;  NextLevel - Advance to next level with transition screen
;============================================================
NextLevel PROC
    SaveAll

    ; Clear any active powerup
    CALL ErasePowerup
    MOV  puActive, 0

    ; Play level complete fanfare
    CALL SoundLevelComplete

    ; Reset ball color state
    MOV  ballColorState, 0

    ; Increment level
    INC  level

    ; Check if player beat all 3 levels
    MOV  AL, level
    CMP  AL, 4
    JL   NL_NoWin
    ; Player has won! Set flag and return - GameLoop will handle win screen
    ; Clean up any on-screen label before showing win screen
    MOV  puMsgActive, 0
    MOV  puMsgTimer, 0
    MOV  gameWon, 1
    RestoreAll
    RET
    NL_NoWin:

    ; Show transition screen (level is now the NEXT level number)
    CALL DrawLevelTransition

    ; Load new level grid
    CALL LoadLevelGrid

    ; Set speed/colors for new level
    CALL SetLevelParams

    ; Reset ball to center
    MOV  ballX, 158
    MOV  ballY, 100
    MOV  oldBallX, 158
    MOV  oldBallY, 100

    ; Reset paddle to normal size (power-up should not carry across levels)
    ; CRITICAL: set oldPaddleW to current (possibly wide) paddleW BEFORE
    ; calling ErasePaddle, so the erase covers the correct pixel width.
    MOV  AX, paddleX
    MOV  oldPaddleX, AX
    MOV  AX, paddleW       ; <-- capture current draw width for correct erase
    MOV  oldPaddleW, AX
    CALL ErasePaddle
    MOV  paddleX, 136
    MOV  paddleW, 48
    MOV  oldPaddleX, 136
    MOV  oldPaddleW, 48    ; <-- keep in sync after reset
    MOV  wideActive, 0
    MOV  puEffect, 0
    MOV  puTimer, 0
    MOV  ballSpeedMod, 0

    ; Dismiss any on-screen powerup message label so it does not bleed
    ; into the new level's transition screen or gameplay.
    MOV  puMsgActive, 0
    MOV  puMsgTimer, 0

    ; Reset all trail positions so no ghost ball dots appear on the new level
    MOV  trailX[0], 0
    MOV  trailX[2], 0
    MOV  trailX[4], 0
    MOV  trailY[0], 0
    MOV  trailY[2], 0
    MOV  trailY[4], 0
    MOV  trailX4, 0
    MOV  trailY4, 0
    MOV  trailHead, 0

    ; Reset transient visual effect timers so they do not fire spuriously
    MOV  flashActive, 0
    MOV  flashTimer, 0
    MOV  paddleGlow, 0
    MOV  rainbowTimer, 0
    MOV  scoreFlash, 0
    MOV  heartPulse, 0
    MOV  dangerGlow, 0
    MOV  puSpinIdx, 0
    MOV  puSpinTick, 0

    ; Redraw full screen for new level
    CALL DrawGameScreen
    CALL DrawPaddlePos
    CALL DrawBallPos

    ; Update HUD
    CALL DrawHUD

    RestoreAll
    RET
NextLevel ENDP

;============================================================
;  Delay - Variable delay based on delayCount
;============================================================
Delay PROC
    PUSH CX
    PUSH DX

    MOV  DX, delayCount
    DLY_Outer:
        MOV  CX, 5
        DLY_Inner:
            LOOP DLY_Inner
        DEC  DX
        JNZ  DLY_Outer

    POP  DX
    POP  CX
    RET
Delay ENDP

;============================================================
;  PC SPEAKER SOUND ROUTINES
;  All use direct port access (no INT) so they return fast.
;  Port 42h = timer channel 2 (frequency divisor)
;  Port 43h = timer control
;  Port 61h = speaker gate (bit0=timer2 enable, bit1=speaker)
;
;  Frequency divisor = 1193180 / Hz
;  Wall bounce  ~480 Hz  divisor = 2486 = 09B6h
;  Brick break  ~880 Hz  divisor = 1356 = 054Ch
;  Paddle hit   ~300 Hz  divisor = 3977 = 0F89h
;  Life lost    ~120 Hz  divisor = 9943 = 26D7h  (low tone)
;  Powerup      ~660 Hz  divisor = 1808 = 0710h
;  Win jingle   ~1046 Hz divisor = 1141 = 0475h
;
;  SpeakerOn  - turns speaker on at given divisor in BX
;  SpeakerOff - turns speaker off
;  Each sound proc: turns on, short busy-wait, turns off.
;  Waits are short enough not to affect gameplay feel.
;============================================================

;------------------------------------------------------------
;  SpeakerOn  Input: BX = divisor (16-bit)
;------------------------------------------------------------
SpeakerOn PROC
    PUSH AX
    ; Program timer channel 2: mode 3 square wave
    MOV  AL, 0B6h
    OUT  43h, AL
    ; Write low byte then high byte of divisor
    MOV  AX, BX
    OUT  42h, AL
    MOV  AL, AH
    OUT  42h, AL
    ; Enable timer 2 + speaker (bits 0 and 1 of port 61h)
    IN   AL, 61h
    OR   AL, 03h
    OUT  61h, AL
    POP  AX
    RET
SpeakerOn ENDP

;------------------------------------------------------------
;  SpeakerOff
;------------------------------------------------------------
SpeakerOff PROC
    PUSH AX
    IN   AL, 61h
    AND  AL, 0FCh       ; clear bits 0 and 1
    OUT  61h, AL
    POP  AX
    RET
SpeakerOff ENDP

;------------------------------------------------------------
;  SoundWallBounce  - HIGH double beep, very short
;  ~2000Hz + ~2400Hz  (very piercing, clearly audible)
;------------------------------------------------------------
SoundWallBounce PROC
    PUSH AX
    PUSH BX
    PUSH CX
    ; ~2000 Hz  div=597=0255h
    MOV  BX, 0255h
    CALL SpeakerOn
    MOV  CX, 80
    SWB_W1: LOOP SWB_W1
    CALL SpeakerOff
    MOV  CX, 20
    SWB_G1: LOOP SWB_G1
    ; ~2400 Hz  div=497=01F1h
    MOV  BX, 01F1h
    CALL SpeakerOn
    MOV  CX, 80
    SWB_W2: LOOP SWB_W2
    CALL SpeakerOff
    POP  CX
    POP  BX
    POP  AX
    RET
SoundWallBounce ENDP

;------------------------------------------------------------
;  SoundBrickBreak  - Sharp satisfying CRACK on brick hit
;
;  Physics: real brick break sounds start with a very sharp
;  high-freq transient (the impact) then drop fast.
;  4-note sequence: ultra-high snap -> descend quickly
;
;  ~3500 Hz (sharp crack)  div=341=0155h
;  ~2800 Hz (pop)          div=426=01AAh
;  ~2093 Hz (drop 1)       div=570=023Ah
;  ~1200 Hz (thud out)     div=994=03E2h
;
;  Loop counts: short enough to feel instant, long enough
;  to be clearly audible on PC speaker at any speed.
;------------------------------------------------------------
SoundBrickBreak PROC
    PUSH AX
    PUSH BX
    PUSH CX

    ; Note 1: ultra-high percussive crack ~3500 Hz
    MOV  BX, 0155h
    CALL SpeakerOn
    MOV  CX, 110           ; slightly longer = louder crack
    SBBR_W1: LOOP SBBR_W1
    CALL SpeakerOff
    MOV  CX, 8             ; very short gap = crisp separation
    SBBR_G1: LOOP SBBR_G1

    ; Note 2: pop ~2800 Hz
    MOV  BX, 01AAh
    CALL SpeakerOn
    MOV  CX, 90
    SBBR_W2: LOOP SBBR_W2
    CALL SpeakerOff
    MOV  CX, 8
    SBBR_G2: LOOP SBBR_G2

    ; Note 3: descend ~2093 Hz
    MOV  BX, 023Ah
    CALL SpeakerOn
    MOV  CX, 90
    SBBR_W3: LOOP SBBR_W3
    CALL SpeakerOff
    MOV  CX, 8
    SBBR_G3: LOOP SBBR_G3

    ; Note 4: low thud out ~1200 Hz  (gives "weight" to the hit)
    MOV  BX, 03E2h
    CALL SpeakerOn
    MOV  CX, 130           ; longer = satisfying decay
    SBBR_W4: LOOP SBBR_W4
    CALL SpeakerOff

    POP  CX
    POP  BX
    POP  AX
    RET
SoundBrickBreak ENDP

;------------------------------------------------------------
;  SoundPaddleHit  - deep thud, 2 notes, punchy
;  ~330Hz -> ~262Hz  (E4->C4, clearly low thud)
;------------------------------------------------------------
SoundPaddleHit PROC
    PUSH AX
    PUSH BX
    PUSH CX
    ; E4 ~330 Hz  div=3615=0E1Fh
    MOV  BX, 0E1Fh
    CALL SpeakerOn
    MOV  CX, 120
    SPH_W1: LOOP SPH_W1
    ; C4 ~262 Hz  div=4556=11CCh
    MOV  BX, 11CCh
    CALL SpeakerOn
    MOV  CX, 140
    SPH_W2: LOOP SPH_W2
    CALL SpeakerOff
    POP  CX
    POP  BX
    POP  AX
    RET
SoundPaddleHit ENDP

;------------------------------------------------------------
;  SoundLifeLost  - 5-note sad melody, clear and audible
;  A5->G5->F5->E5->C5  (one octave up from before)
;------------------------------------------------------------
SoundLifeLost PROC
    PUSH AX
    PUSH BX
    PUSH CX
    ; A5 ~880 Hz  div=1356=054Ch
    MOV  BX, 054Ch
    CALL SpeakerOn
    MOV  CX, 500
    SLL_W1: LOOP SLL_W1
    CALL SpeakerOff
    MOV  CX, 30
    SLL_G1: LOOP SLL_G1
    ; G5 ~784 Hz  div=1522=05F2h
    MOV  BX, 05F2h
    CALL SpeakerOn
    MOV  CX, 500
    SLL_W2: LOOP SLL_W2
    CALL SpeakerOff
    MOV  CX, 30
    SLL_G2: LOOP SLL_G2
    ; F5 ~698 Hz  div=1709=06ADh
    MOV  BX, 06ADh
    CALL SpeakerOn
    MOV  CX, 500
    SLL_W3: LOOP SLL_W3
    CALL SpeakerOff
    MOV  CX, 30
    SLL_G3: LOOP SLL_G3
    ; E5 ~659 Hz  div=1811=0713h
    MOV  BX, 0713h
    CALL SpeakerOn
    MOV  CX, 500
    SLL_W4: LOOP SLL_W4
    CALL SpeakerOff
    MOV  CX, 30
    SLL_G4: LOOP SLL_G4
    ; C5 ~523 Hz  div=2281=08E9h
    MOV  BX, 08E9h
    CALL SpeakerOn
    MOV  CX, 700
    SLL_W5: LOOP SLL_W5
    CALL SpeakerOff
    POP  CX
    POP  BX
    POP  AX
    RET
SoundLifeLost ENDP

;------------------------------------------------------------
;  SoundPowerup  - 4-note happy arpeggio, bright + fast
;  C5->E5->G5->C6
;------------------------------------------------------------
SoundPowerup PROC
    PUSH AX
    PUSH BX
    PUSH CX
    ; C5 ~523 Hz  div=2281=08E9h
    MOV  BX, 08E9h
    CALL SpeakerOn
    MOV  CX, 200
    SPU_W1: LOOP SPU_W1
    CALL SpeakerOff
    MOV  CX, 25
    SPU_G1: LOOP SPU_G1
    ; E5 ~659 Hz  div=1811=0713h
    MOV  BX, 0713h
    CALL SpeakerOn
    MOV  CX, 200
    SPU_W2: LOOP SPU_W2
    CALL SpeakerOff
    MOV  CX, 25
    SPU_G2: LOOP SPU_G2
    ; G5 ~784 Hz  div=1522=05F2h
    MOV  BX, 05F2h
    CALL SpeakerOn
    MOV  CX, 200
    SPU_W3: LOOP SPU_W3
    CALL SpeakerOff
    MOV  CX, 25
    SPU_G3: LOOP SPU_G3
    ; C6 ~1047 Hz  div=1140=0474h
    MOV  BX, 0474h
    CALL SpeakerOn
    MOV  CX, 300
    SPU_W4: LOOP SPU_W4
    CALL SpeakerOff
    POP  CX
    POP  BX
    POP  AX
    RET
SoundPowerup ENDP

;------------------------------------------------------------
;  SoundLevelComplete  - 6-note victory fanfare, loud + fast
;  C6->E6->G6->C7->E7->G7  (two octaves up, very bright)
;------------------------------------------------------------
SoundLevelComplete PROC
    PUSH AX
    PUSH BX
    PUSH CX
    ; C6 ~1047 Hz  div=1140=0474h
    MOV  BX, 0474h
    CALL SpeakerOn
    MOV  CX, 250
    SLC_W1: LOOP SLC_W1
    CALL SpeakerOff
    MOV  CX, 20
    SLC_G1: LOOP SLC_G1
    ; E6 ~1319 Hz  div=904=0388h
    MOV  BX, 0388h
    CALL SpeakerOn
    MOV  CX, 250
    SLC_W2: LOOP SLC_W2
    CALL SpeakerOff
    MOV  CX, 20
    SLC_G2: LOOP SLC_G2
    ; G6 ~1568 Hz  div=761=02F9h
    MOV  BX, 02F9h
    CALL SpeakerOn
    MOV  CX, 250
    SLC_W3: LOOP SLC_W3
    CALL SpeakerOff
    MOV  CX, 20
    SLC_G3: LOOP SLC_G3
    ; C7 ~2093 Hz  div=570=023Ah
    MOV  BX, 023Ah
    CALL SpeakerOn
    MOV  CX, 250
    SLC_W4: LOOP SLC_W4
    CALL SpeakerOff
    MOV  CX, 20
    SLC_G4: LOOP SLC_G4
    ; E7 ~2637 Hz  div=452=01C4h
    MOV  BX, 01C4h
    CALL SpeakerOn
    MOV  CX, 250
    SLC_W5: LOOP SLC_W5
    CALL SpeakerOff
    MOV  CX, 20
    SLC_G5: LOOP SLC_G5
    ; G7 ~3136 Hz  div=380=017Ch
    MOV  BX, 017Ch
    CALL SpeakerOn
    MOV  CX, 400
    SLC_W6: LOOP SLC_W6
    CALL SpeakerOff
    POP  CX
    POP  BX
    POP  AX
    RET
SoundLevelComplete ENDP

;------------------------------------------------------------
;  SoundGameOver  - 4-note funeral, slow + clearly sad
;  B4->A4->G4->E4  (slow, heavy, low)
;------------------------------------------------------------
SoundGameOver PROC
    PUSH AX
    PUSH BX
    PUSH CX
    ; B4 ~494 Hz  div=2416=0970h
    MOV  BX, 0970h
    CALL SpeakerOn
    MOV  CX, 900
    SGO_W1: LOOP SGO_W1
    CALL SpeakerOff
    MOV  CX, 80
    SGO_G1: LOOP SGO_G1
    ; A4 ~440 Hz  div=2712=0A98h
    MOV  BX, 0A98h
    CALL SpeakerOn
    MOV  CX, 900
    SGO_W2: LOOP SGO_W2
    CALL SpeakerOff
    MOV  CX, 80
    SGO_G2: LOOP SGO_G2
    ; G4 ~392 Hz  div=3044=0BE4h
    MOV  BX, 0BE4h
    CALL SpeakerOn
    MOV  CX, 900
    SGO_W3: LOOP SGO_W3
    CALL SpeakerOff
    MOV  CX, 80
    SGO_G3: LOOP SGO_G3
    ; E4 ~330 Hz  div=3615=0E1Fh
    MOV  BX, 0E1Fh
    CALL SpeakerOn
    MOV  CX, 1400
    SGO_W4: LOOP SGO_W4
    CALL SpeakerOff
    POP  CX
    POP  BX
    POP  AX
    RET
SoundGameOver ENDP

;------------------------------------------------------------
;  SoundBallLaunch  - rising 2-note blip, snappy
;  ~1047Hz -> ~2093Hz  (C6->C7, one octave jump)
;------------------------------------------------------------
SoundBallLaunch PROC
    PUSH AX
    PUSH BX
    PUSH CX
    ; C6 ~1047 Hz  div=1140=0474h
    MOV  BX, 0474h
    CALL SpeakerOn
    MOV  CX, 180
    SBLA_W1: LOOP SBLA_W1
    CALL SpeakerOff
    MOV  CX, 35
    SBLA_G1: LOOP SBLA_G1
    ; C7 ~2093 Hz  div=570=023Ah
    MOV  BX, 023Ah
    CALL SpeakerOn
    MOV  CX, 220
    SBLA_W2: LOOP SBLA_W2
    CALL SpeakerOff
    POP  CX
    POP  BX
    POP  AX
    RET
SoundBallLaunch ENDP

;------------------------------------------------------------
;  SoundWidePaddle  - wobble effect, higher pitch
;  ~880Hz <-> ~988Hz alternating (A5 <-> B5)
;------------------------------------------------------------
SoundWidePaddle PROC
    PUSH AX
    PUSH BX
    PUSH CX
    MOV  AH, 3           ; 3 pairs (was 5)
    SWP_Loop:
        ; A5 ~880 Hz  div=1356=054Ch
        MOV  BX, 054Ch
        CALL SpeakerOn
        MOV  CX, 90
        SWP_W1: LOOP SWP_W1
        CALL SpeakerOff
        ; B5 ~988 Hz  div=1208=04B8h
        MOV  BX, 04B8h
        CALL SpeakerOn
        MOV  CX, 90
        SWP_W2: LOOP SWP_W2
        CALL SpeakerOff
        DEC  AH
        JNZ  SWP_Loop
    POP  CX
    POP  BX
    POP  AX
    RET
SoundWidePaddle ENDP

;------------------------------------------------------------
;  SoundSlowBall  - 3 deep pulses, slow + low
;  ~262Hz (C4) pulsed 3 times
;------------------------------------------------------------
SoundSlowBall PROC
    PUSH AX
    PUSH BX
    PUSH CX
    MOV  AH, 2           ; 2 pulses (was 3)
    SSB_Loop:
        ; C4 ~262 Hz  div=4556=11CCh
        MOV  BX, 11CCh
        CALL SpeakerOn
        MOV  CX, 500
        SSB_W1: LOOP SSB_W1
        CALL SpeakerOff
        MOV  CX, 200
        SSB_G1: LOOP SSB_G1
        DEC  AH
        JNZ  SSB_Loop
    POP  CX
    POP  BX
    POP  AX
    RET
SoundSlowBall ENDP

;------------------------------------------------------------
;  SoundFastBall  - rapid 3-note ascending, high + snappy
;  ~1047->~1568->~2093  (C6->G6->C7)
;------------------------------------------------------------
SoundFastBall PROC
    PUSH AX
    PUSH BX
    PUSH CX
    ; C6 ~1047 Hz  div=1140=0474h
    MOV  BX, 0474h
    CALL SpeakerOn
    MOV  CX, 90
    SFB_W1: LOOP SFB_W1
    CALL SpeakerOff
    MOV  CX, 20
    SFB_G1: LOOP SFB_G1
    ; G6 ~1568 Hz  div=761=02F9h
    MOV  BX, 02F9h
    CALL SpeakerOn
    MOV  CX, 90
    SFB_W2: LOOP SFB_W2
    CALL SpeakerOff
    MOV  CX, 20
    SFB_G2: LOOP SFB_G2
    ; C7 ~2093 Hz  div=570=023Ah
    MOV  BX, 023Ah
    CALL SpeakerOn
    MOV  CX, 140
    SFB_W3: LOOP SFB_W3
    CALL SpeakerOff
    POP  CX
    POP  BX
    POP  AX
    RET
SoundFastBall ENDP

;============================================================
;  MOUSE SUPPORT
;  InitMouse  - reset driver, set range, set mouseAvail flag
;  PollMouse  - read X, map to paddle position
;============================================================

;------------------------------------------------------------
;  InitMouse
;------------------------------------------------------------
InitMouse PROC
    PUSH AX
    PUSH BX
    PUSH CX
    PUSH DX

    ; INT 33h AX=0000 = reset mouse driver
    MOV  AX, 0000h
    INT  33h
    ; AX=FFFFh means driver OK, BX=# of buttons
    CMP  AX, 0FFFFh
    JNE  IM_NoMouse
    MOV  mouseAvail, 1

    ; DOSBox Mode 13h: mouse driver uses 0..638 mickey range
    ; (internally doubles the 320px screen to 640 virtual coords)
    ; Setting range 0..638 lets mouse reach both screen edges fully
    MOV  AX, 0007h
    MOV  CX, 0
    MOV  DX, 638
    INT  33h

    IM_NoMouse:
    POP  DX
    POP  CX
    POP  BX
    POP  AX
    RET
InitMouse ENDP

;------------------------------------------------------------
;  PollMouse  - read mouse X and move paddle to match
;  Only runs if mouseAvail=1
;------------------------------------------------------------
PollMouse PROC
    PUSH AX
    PUSH BX
    PUSH CX
    PUSH DX

    CMP  mouseAvail, 1
    JNE  PM_Done

    ; INT 33h AX=0003 = get position and button status
    ; Returns: BX=buttons, CX=X(0..639 mickeys), DX=Y
    MOV  AX, 0003h
    INT  33h

    ; CX = mickeys 0..638 (DOSBox Mode 13h virtual range)
    ; INVERSION FIX: DOSBox reports inverted X, so flip it
    ;   realX = 638 - CX
    ;   paddleX = realX * (320 - paddleW) / 638
    MOV  mouseX, CX

    ; Flip: AX = 638 - CX
    MOV  AX, 638
    SUB  AX, CX

    MOV  BX, 320
    SUB  BX, paddleW        ; BX = max paddle X
    MUL  BX                 ; DX:AX = flipped * (320-paddleW)
    MOV  BX, 638
    DIV  BX                 ; AX = paddleX (0..320-paddleW)
    ; AX is now the correct paddleX for full-screen mouse coverage
    ; Clamp: >= 0 (already unsigned, can't be negative)
    CMP  AX, 0
    JGE  PM_ChkRight
    MOV  AX, 0
    PM_ChkRight:
    ; Clamp: paddleX+paddleW <= 320
    MOV  BX, AX
    ADD  BX, paddleW
    CMP  BX, 320
    JLE  PM_SetPaddle
    MOV  AX, 320
    SUB  AX, paddleW
    PM_SetPaddle:
    ; Only redraw if position actually changed
    MOV  BX, paddleX
    CMP  AX, BX
    JE   PM_Done
    MOV  oldPaddleX, BX
    MOV  paddleX, AX
    MOV  AL, COL_BLACK
    MOV  CX, oldPaddleX
    CMP  CX, 0
    JE   PM_NoDec
    DEC  CX               ; 1 pixel left (guard: only if CX>0)
    PM_NoDec:
    MOV  DX, 184
    MOV  BX, oldPaddleW
    ADD  BX, 2            ; +2 for wide outer border
    MOV  SI, BX
    MOV  DI, 7            ; 7 rows to cover wide outer border
    CALL FRect
    CALL DrawPaddlePos

    PM_Done:
    POP  DX
    POP  CX
    POP  BX
    POP  AX
    RET
PollMouse ENDP

;============================================================
;  VISUAL EFFECTS
;============================================================

;------------------------------------------------------------
;  PushTrail  - push current ball position into trail buffer
;  Also shifts oldest 3-slot value into trailX4/Y4 (4th ghost)
;  Input: CX=ballX, DX=ballY
;------------------------------------------------------------
PushTrail PROC
    PUSH AX
    PUSH BX
    PUSH SI

    ; Shift: move slot[trailHead from 2 steps back] into trailX4
    ; Simple: copy whatever will be overwritten into slot4 first
    MOV  AL, trailHead
    MOV  AH, 0
    SHL  AX, 1
    MOV  SI, AX
    ; Save oldest slot into 4th ghost
    MOV  AX, trailX[SI]
    MOV  trailX4, AX
    MOV  AX, trailY[SI]
    MOV  trailY4, AX

    ; Now write new position into trailHead slot
    MOV  trailX[SI], CX
    MOV  trailY[SI], DX

    ; Advance head: (trailHead+1) mod 3
    MOV  AL, trailHead
    INC  AL
    CMP  AL, 3
    JB   PT_NoWrap
    MOV  AL, 0
    PT_NoWrap:
    MOV  trailHead, AL

    POP  SI
    POP  BX
    POP  AX
    RET
PushTrail ENDP

;------------------------------------------------------------
;  DrawTrail  - draw 4 trail dots with fading colors
;  Colors: slot0=COL_LGRAY slot1=COL_DGRAY slot2=COL_DGRAY(dim)
;  Plus trailX4/trailY4 as 4th (darkest=COL_DGRAY small)
;------------------------------------------------------------
DrawTrail PROC
    PUSH AX
    PUSH CX
    PUSH DX
    PUSH SI
    PUSH DI

    ; Slot 0 - light gray (newest ghost)
    MOV  CX, trailX[0]
    MOV  DX, trailY[0]
    CMP  CX, 0
    JE   DT_Sl1
    CMP  DX, 0
    JE   DT_Sl1
    MOV  AL, COL_LGRAY
    MOV  SI, 3
    MOV  DI, 3
    CALL FRect
    DT_Sl1:
    ; Slot 1 - dark gray
    MOV  CX, trailX[2]
    MOV  DX, trailY[2]
    CMP  CX, 0
    JE   DT_Sl2
    CMP  DX, 0
    JE   DT_Sl2
    MOV  AL, COL_DGRAY
    MOV  SI, 3
    MOV  DI, 3
    CALL FRect
    DT_Sl2:
    ; Slot 2 - darker (use color 8 with 2x2)
    MOV  CX, trailX[4]
    MOV  DX, trailY[4]
    CMP  CX, 0
    JE   DT_Sl3
    CMP  DX, 0
    JE   DT_Sl3
    MOV  AL, COL_DGRAY
    MOV  SI, 2
    MOV  DI, 2
    CALL FRect
    DT_Sl3:
    ; Slot 3 (trailX4/trailY4) - darkest (1-pixel dot using dark gray)
    MOV  CX, trailX4
    MOV  DX, trailY4
    CMP  CX, 0
    JE   DT_Done
    CMP  DX, 0
    JE   DT_Done
    MOV  AL, COL_DGRAY
    MOV  SI, 1
    MOV  DI, 1
    CALL FRect
    DT_Done:

    POP  DI
    POP  SI
    POP  DX
    POP  CX
    POP  AX
    RET
DrawTrail ENDP

;------------------------------------------------------------
;  EraseTrail  - erase all 4 trail slots (black)
;------------------------------------------------------------
EraseTrail PROC
    PUSH AX
    PUSH CX
    PUSH DX
    PUSH SI
    PUSH DI

    ; Erase slot 0 (3x3)
    MOV  CX, trailX[0]
    MOV  DX, trailY[0]
    CMP  CX, 0
    JE   ET_Sl1
    CMP  DX, 0
    JE   ET_Sl1
    MOV  AL, COL_BLACK
    MOV  SI, 3
    MOV  DI, 3
    CALL FRect
    ET_Sl1:
    ; Erase slot 1
    MOV  CX, trailX[2]
    MOV  DX, trailY[2]
    CMP  CX, 0
    JE   ET_Sl2
    CMP  DX, 0
    JE   ET_Sl2
    MOV  AL, COL_BLACK
    MOV  SI, 3
    MOV  DI, 3
    CALL FRect
    ET_Sl2:
    ; Erase slot 2
    MOV  CX, trailX[4]
    MOV  DX, trailY[4]
    CMP  CX, 0
    JE   ET_Sl3
    CMP  DX, 0
    JE   ET_Sl3
    MOV  AL, COL_BLACK
    MOV  SI, 2
    MOV  DI, 2
    CALL FRect
    ET_Sl3:
    ; Erase slot 3 (trailX4/Y4)
    MOV  CX, trailX4
    MOV  DX, trailY4
    CMP  CX, 0
    JE   ET_Done
    CMP  DX, 0
    JE   ET_Done
    MOV  AL, COL_BLACK
    MOV  SI, 1
    MOV  DI, 1
    CALL FRect
    ET_Done:

    POP  DI
    POP  SI
    POP  DX
    POP  CX
    POP  AX
    RET
EraseTrail ENDP

;------------------------------------------------------------
;  TriggerFlash  - arm a white flash at broken brick
;  Input: CX=brickX, DX=brickY
;------------------------------------------------------------
TriggerFlash PROC
    PUSH AX
    MOV  flashX, CX
    MOV  flashY, DX
    MOV  flashActive, 1
    MOV  flashTimer, 2      ; 2 frames of white flash
    POP  AX
    RET
TriggerFlash ENDP

;------------------------------------------------------------
;  TickFlash  - called each frame; draws/erases brick flash
;------------------------------------------------------------
TickFlash PROC
    PUSH AX
    PUSH CX
    PUSH DX
    PUSH SI
    PUSH DI

    CMP  flashActive, 1
    JE  salsa6
JMP TF_Done
salsa6:
    MOV  AL, flashTimer
    CMP  AL, 2
    JNE  TF_ChkOne

    ; Frame 1: skip white draw (white causes the ghost-brick bug).
    ; Just decrement and fall through to the black-erase + neighbour-redraw pass.
    DEC  flashTimer

    TF_ChkOne:
    CMP  flashTimer, 1
    JE  salsa7
JMP TF_Expire
salsa7:
    ; Frame 2: erase flash with black
    MOV  AL, COL_BLACK
    MOV  CX, flashX
    MOV  DX, flashY
    MOV  SI, 30
    MOV  DI, 14
    CALL FRect
    DEC  flashTimer

    ; Now redraw any ALIVE bricks that overlap this flash area
    ; (needed when flash position overlaps a neighbouring live brick)
    PUSH BP
    MOV  BP, 0
    TF_BrickLoop:
        CMP  BP, 70
        JGE  TF_BrickDone
        PUSH BX
        MOV  BX, OFFSET brickGrid
        ADD  BX, BP
        MOV  AL, [BX]
        POP  BX
        CMP  AL, 0
        JE   TF_BrickNext

        ; Get brick pixel coords
        PUSH CX
        PUSH DX
        MOV  AX, BP
        CALL GetBrickXY     ; CX=brickX, DX=brickY

        ; Check X overlap: brickX < flashX+30  AND  brickX+30 > flashX
        MOV  AX, flashX
        ADD  AX, 30
        CMP  CX, AX
        JGE  TF_BrickSkip

        MOV  AX, CX
        ADD  AX, 30
        CMP  AX, flashX
        JLE  TF_BrickSkip

        ; Check Y overlap: brickY < flashY+14  AND  brickY+14 > flashY
        MOV  AX, flashY
        ADD  AX, 14
        CMP  DX, AX
        JGE  TF_BrickSkip

        MOV  AX, DX
        ADD  AX, 14
        CMP  AX, flashY
        JLE  TF_BrickSkip

        ; Overlapping alive brick - redraw it
        PUSH BP
        PUSH CX
        PUSH DX
        MOV  AX, BP
        MOV  AH, 0
        MOV  BL, 10
        DIV  BL
        MOV  BH, 0
        MOV  BL, AL
        MOV  AL, rowColors[BX]
        POP  DX
        POP  CX
        CALL DrawBrick
        POP  BP
        JMP  TF_BrickNext
        TF_BrickSkip:
        POP  DX
        POP  CX
    TF_BrickNext:
        INC  BP
        JMP  TF_BrickLoop
    TF_BrickDone:
    POP  BP
    JMP  TF_Done

    TF_Expire:
    MOV  flashActive, 0

    TF_Done:
    POP  DI
    POP  SI
    POP  DX
    POP  CX
    POP  AX
    RET
TickFlash ENDP

;------------------------------------------------------------
;  TriggerPaddleGlow  - arm glow, rainbow shimmer, heart pulse
;------------------------------------------------------------
TriggerPaddleGlow PROC
    MOV  paddleGlow, 4      ; 4 frames of glow
    MOV  rainbowTimer, 5    ; 5 frames of rainbow shimmer
    MOV  rainbowIdx, 0      ; start from first rainbow color
    MOV  heartPulse, 3      ; 3 frames of bright red hearts
    RET
TriggerPaddleGlow ENDP

;------------------------------------------------------------
;  TickPaddleGlow  - draw/erase glow line above paddle
;------------------------------------------------------------
TickPaddleGlow PROC
    PUSH AX
    PUSH CX
    PUSH DX
    PUSH SI
    PUSH DI

    CMP  paddleGlow, 0
    JE   TPG_Done

    ; Black out previous glow line position first
    MOV  AL, COL_BLACK
    MOV  CX, oldPaddleX
    MOV  DX, 186
    MOV  SI, oldPaddleW
    MOV  DI, 6
    CALL FRect

    ; Draw cyan glow line at current paddle position
    MOV  AL, COL_LCYAN
    MOV  CX, paddleX
    MOV  DX, 184
    MOV  SI, paddleW
    MOV  DI, 1
    CALL FRect

    DEC  paddleGlow
    CMP  paddleGlow, 0
    JNE  TPG_Done

    ; Glow expired: erase that line
    MOV  AL, COL_BLACK
    MOV  CX, paddleX
    MOV  DX, 186
    MOV  SI, paddleW
    MOV  DI, 6
    CALL FRect

    TPG_Done:
    POP  DI
    POP  SI
    POP  DX
    POP  CX
    POP  AX
    RET
TickPaddleGlow ENDP

;------------------------------------------------------------
;  TickRainbow  - cycle rainbow shimmer across paddle for 5 frames
;  Calls DrawPaddlePos each frame with different color
;------------------------------------------------------------
TickRainbow PROC
    PUSH AX
    PUSH CX
    PUSH DX
    PUSH SI
    PUSH DI

    CMP  rainbowTimer, 0
    JE   TRB_Done

    ; Advance color index each frame
    MOV  AL, rainbowIdx
    INC  AL
    AND  AL, 07h
    MOV  rainbowIdx, AL

    ; Black rect at current paddle position, then redraw with shimmer color
    MOV  AL, COL_BLACK
    MOV  CX, paddleX
    MOV  DX, 186
    MOV  SI, paddleW
    MOV  DI, 6
    CALL FRect
    CALL DrawPaddlePos

    DEC  rainbowTimer
    CMP  rainbowTimer, 0
    JNE  TRB_Done
    ; Shimmer done: black rect then redraw normal color
    MOV  AL, COL_BLACK
    MOV  CX, paddleX
    MOV  DX, 186
    MOV  SI, paddleW
    MOV  DI, 6
    CALL FRect
    CALL DrawPaddlePos

    TRB_Done:
    POP  DI
    POP  SI
    POP  DX
    POP  CX
    POP  AX
    RET
TickRainbow ENDP

;------------------------------------------------------------
;  TickScoreFlash - yellow flash on score area for 4 frames
;------------------------------------------------------------
TickScoreFlash PROC
    PUSH AX
    PUSH CX
    PUSH DX
    PUSH SI
    PUSH DI

    CMP  scoreFlash, 0
    JE   TSF_Done

    ; Draw yellow box over score segment (x=241..319, y=0..14)
    MOV  AL, COL_YELLOW
    MOV  CX, 241
    MOV  DX, 0
    MOV  SI, 78
    MOV  DI, 14
    CALL FillRect

    DEC  scoreFlash
    CMP  scoreFlash, 0
    JNE  TSF_Done
    ; Flash done: restore normal HUD
    CALL DrawHUD

    TSF_Done:
    POP  DI
    POP  SI
    POP  DX
    POP  CX
    POP  AX
    RET
TickScoreFlash ENDP

;------------------------------------------------------------
;  TickHeartPulse - bright red hearts for 3 frames on paddle bounce
;------------------------------------------------------------
TickHeartPulse PROC
    PUSH AX
    PUSH BX
    PUSH CX
    PUSH DX
    PUSH SI
    PUSH DI

    CMP  heartPulse, 0
    JE   THP_Done

    ; Overdraw hearts in bright red
    MOV  AL, COL_LRED
    MOV  CX, 104
    MOV  DX, 3
    MOV  SI, 8
    MOV  DI, 8
    CALL FillRect
    MOV  AL, COL_WHITE
    MOV  CX, 104
    MOV  DX, 3
    MOV  SI, 8
    MOV  DI, 8
    CALL DrawOutRect

    MOV  AL, COL_LRED
    MOV  CX, 114
    MOV  DX, 3
    MOV  SI, 8
    MOV  DI, 8
    CALL FillRect
    MOV  AL, COL_WHITE
    MOV  CX, 114
    MOV  DX, 3
    MOV  SI, 8
    MOV  DI, 8
    CALL DrawOutRect

    MOV  AL, COL_LRED
    MOV  CX, 124
    MOV  DX, 3
    MOV  SI, 8
    MOV  DI, 8
    CALL FillRect
    MOV  AL, COL_WHITE
    MOV  CX, 124
    MOV  DX, 3
    MOV  SI, 8
    MOV  DI, 8
    CALL DrawOutRect

    DEC  heartPulse

    THP_Done:
    POP  DI
    POP  SI
    POP  DX
    POP  CX
    POP  BX
    POP  AX
    RET
TickHeartPulse ENDP

;------------------------------------------------------------
;  TickHUDColor - slowly cycle HUD divider line colors
;  Every 8 frames change color
;------------------------------------------------------------
TickHUDColor PROC
    PUSH AX
    PUSH CX
    PUSH DX
    PUSH SI
    PUSH DI

    INC  hudColorTick
    MOV  AX, hudColorTick
    AND  AX, 0007h          ; check if multiple of 8
    CMP  AX, 0
    JNE  THC_Done

    ; Advance color index 0..4
    MOV  AL, hudColorIdx
    INC  AL
    CMP  AL, 5
    JB   THC_NoWrap
    MOV  AL, 0
    THC_NoWrap:
    MOV  hudColorIdx, AL

    ; Pick divider color
    CMP  AL, 0
    JE   THC_C0
    CMP  AL, 1
    JE   THC_C1
    CMP  AL, 2
    JE   THC_C2
    CMP  AL, 3
    JE   THC_C3
    MOV  AL, COL_LMAG
    JMP  THC_Draw
    THC_C0: MOV  AL, COL_WHITE
    JMP  THC_Draw
    THC_C1: MOV  AL, COL_CYAN
    JMP  THC_Draw
    THC_C2: MOV  AL, COL_YELLOW
    JMP  THC_Draw
    THC_C3: MOV  AL, COL_LGREEN

    THC_Draw:
    ; Redraw the 3 vertical divider lines with new color
    MOV  CX, 80
    MOV  DX, 0
    MOV  SI, 1
    MOV  DI, 15
    CALL FillRect
    MOV  CX, 160
    MOV  DX, 0
    MOV  SI, 1
    MOV  DI, 15
    CALL FillRect
    MOV  CX, 240
    MOV  DX, 0
    MOV  SI, 1
    MOV  DI, 15
    CALL FillRect

    THC_Done:
    POP  DI
    POP  SI
    POP  DX
    POP  CX
    POP  AX
    RET
TickHUDColor ENDP

;------------------------------------------------------------
;  TickDangerZone - glow red at bottom when ball is low
;------------------------------------------------------------
TickDangerZone PROC
    PUSH AX
    PUSH CX
    PUSH DX
    PUSH SI
    PUSH DI

    ; Check if ball Y > 155
    MOV  AX, ballY
    CMP  AX, 155
    JGE  TDZ_ShowGlow

    ; Ball not in danger zone: clear glow if it was on
    CMP  dangerGlow, 0
    JE   TDZ_Done
    MOV  dangerGlow, 0
    ; Erase danger glow strip (y=191..192)
    MOV  AL, COL_BLACK
    MOV  CX, 2
    MOV  DX, 193
    MOV  SI, 316
    MOV  DI, 2
    CALL FillRect
    JMP  TDZ_Done

    TDZ_ShowGlow:
    MOV  dangerGlow, 1
    ; Draw pulsing red strip at bottom (y=193)
    MOV  AL, COL_LRED
    MOV  CX, 2
    MOV  DX, 193
    MOV  SI, 316
    MOV  DI, 2
    CALL FillRect
    ; Also draw faint red glow strip at y=191 for more intensity
    MOV  AL, COL_RED
    MOV  CX, 2
    MOV  DX, 191
    MOV  SI, 316
    MOV  DI, 1
    CALL FillRect

    TDZ_Done:
    POP  DI
    POP  SI
    POP  DX
    POP  CX
    POP  AX
    RET
TickDangerZone ENDP

;------------------------------------------------------------
;  TickPowerupSpin - cycle powerup border color when falling
;  Cycles cyan->yellow->green->red every 3 frames
;------------------------------------------------------------
TickPowerupSpin PROC
    PUSH AX
    PUSH BX
    PUSH CX
    PUSH DX
    PUSH SI
    PUSH DI

    CMP  puActive, 1
    JNE  TPS_Done

    ; Increment tick
    MOV  AL, puSpinTick
    INC  AL
    CMP  AL, 3
    JB   TPS_NoAdv
    MOV  AL, 0
    ; Advance color index 0..3
    MOV  BL, puSpinIdx
    INC  BL
    AND  BL, 03h
    MOV  puSpinIdx, BL
    TPS_NoAdv:
    MOV  puSpinTick, AL

    ; Redraw powerup outer border with spin color
    MOV  BL, puSpinIdx
    MOV  BH, 0
    CMP  BX, 0
    JE   TPS_C0
    CMP  BX, 1
    JE   TPS_C1
    CMP  BX, 2
    JE   TPS_C2
    MOV  AL, COL_LRED
    JMP  TPS_Draw
    TPS_C0: MOV  AL, COL_LCYAN
    JMP  TPS_Draw
    TPS_C1: MOV  AL, COL_YELLOW
    JMP  TPS_Draw
    TPS_C2: MOV  AL, COL_LGREEN

    TPS_Draw:
    MOV  CX, puX
    MOV  DX, puY
    MOV  SI, 8
    MOV  DI, 8
    CALL DrawOutRect

    TPS_Done:
    POP  DI
    POP  SI
    POP  DX
    POP  CX
    POP  BX
    POP  AX
    RET
TickPowerupSpin ENDP


;============================================================
;  GameLoop - Main game loop (runs until ESC or game over)
;============================================================
GameLoop PROC
    SaveAll

    ; Initialize mouse (safe even if no driver present)
    CALL InitMouse

    CALL DrawGameScreen
    CALL DrawPaddlePos
    CALL DrawBallPos
    CALL SoundBallLaunch      ; rising blip at game start

    GL_Frame:
        ; Tick powerup effect timer
        CALL TickPowerupEffect

        ; Tick powerup message label
        CALL TickPuMsg

        ; Tick visual effects
        CALL TickFlash
        CALL TickPaddleGlow
        CALL TickRainbow
        CALL TickScoreFlash
        CALL TickHeartPulse
        CALL TickHUDColor
        CALL TickDangerZone
        CALL TickPowerupSpin

        ; Poll mouse and move paddle if mouse is present
        CALL PollMouse

        ; Update random seed each frame using BIOS timer tick
        PUSH AX
        PUSH BX
        MOV  AH, 00h
        INT  1Ah              ; CX:DX = tick count
        XOR  AX, DX
        ADD  randSeed, AX
        POP  BX
        POP  AX

        ; Check keyboard (non-blocking)
        MOV  AH, 01h
        INT  16h
        JNZ salsa
JMP  GL_NoKey
salsa:
        MOV  AH, 00h
        INT  16h

        CMP  AH, SC_ESC
        JNE  GL_NotEsc
        JMP  GL_Exit
        GL_NotEsc:

        ; --- P KEY: PAUSE TOGGLE ---
        CMP  AH, 19h          ; scan code for P
        JNE  GL_NotPause
        CMP  gamePaused, 1
        JE   GL_Unpause
        ; Pause: draw PAUSED banner
        MOV  gamePaused, 1
        ; FIX: dismiss powerup label while paused to avoid overlap
        CMP  puMsgActive, 1
        JNE  GL_PauseBanner
        CALL ErasePuMsgLabel
        GL_PauseBanner:
        MOV  AL, COL_BLACK
        MOV  CX, 100
        MOV  DX, 90
        MOV  SI, 120
        MOV  DI, 14
        CALL FillRect
        MOV  AL, COL_YELLOW
        MOV  CX, 100
        MOV  DX, 90
        MOV  SI, 120
        MOV  DI, 14
        CALL DrawOutRect
        MOV  DH, 12
        MOV  DL, 14
        MOV  BL, COL_YELLOW
        MOV  SI, OFFSET s_paused
        CALL PutStr13
        JMP  GL_Frame
        GL_Unpause:
        ; Resume: fully restore game screen to remove PAUSED banner
        MOV  gamePaused, 0
        CALL DrawGameScreen
        CALL DrawPaddlePos
        CALL DrawBallPos
        ; Redraw powerup if it was falling
        CMP  puActive, 1
        JNE  GL_UnpauseDone
        ; Re-save background at current puX/puY then redraw sprite
        MOV  CX, puX
        MOV  DX, puY
        CALL SaveBg
        CALL DrawPowerup
        GL_UnpauseDone:
        JMP  GL_Frame
        GL_NotPause:

        ; If paused, skip all other key processing
        CMP  gamePaused, 1
        JNE salsa1
JMP  GL_Frame
salsa1:
        CMP  AH, SC_LEFT
        JNE  GL_ChkRight
        MOV  AX, paddleX
        MOV  oldPaddleX, AX
        CMP  AX, 4
        JL   GL_ClampLeft
        SUB  AX, 4
        JMP  GL_SetLeft
        GL_ClampLeft:
        MOV  AX, 0
        GL_SetLeft:
        MOV  paddleX, AX
        MOV  AL, COL_BLACK
        MOV  CX, oldPaddleX
        CMP  CX, 0
        JE   GL_EL_NoDec
        DEC  CX               ; 1 pixel left (guard: only if CX>0)
        GL_EL_NoDec:
        MOV  DX, 184
        MOV  BX, oldPaddleW
        ADD  BX, 2            ; +2 for wide outer border
        MOV  SI, BX
        MOV  DI, 7            ; 7 rows to cover wide outer border
        CALL FRect
        CALL DrawPaddlePos
        JMP  GL_NoKey

        GL_ChkRight:
        CMP  AH, SC_RIGHT
        JNE  GL_NoKey
        MOV  AX, paddleX
        MOV  oldPaddleX, AX
        ADD  AX, 4
        MOV  BX, AX
        ADD  BX, paddleW
        CMP  BX, 319           ; FIX: clamp so paddle right edge stays at 319 max
        JLE  GL_SetRight
        MOV  AX, 319
        SUB  AX, paddleW
        GL_SetRight:
        MOV  paddleX, AX
        MOV  AL, COL_BLACK
        MOV  CX, oldPaddleX
        CMP  CX, 0
        JE   GL_ER_NoDec
        DEC  CX               ; 1 pixel left (guard: only if CX>0)
        GL_ER_NoDec:
        MOV  DX, 184
        MOV  BX, oldPaddleW
        ADD  BX, 2            ; +2 for wide outer border
        MOV  SI, BX
        MOV  DI, 7            ; 7 rows to cover wide outer border
        CALL FRect
        CALL DrawPaddlePos

    GL_NoKey:
        ; If paused, skip all game updates
        CMP  gamePaused, 1
        JNE  salsa3
JMP GL_PausedHalt
salsa3:
        ; Move powerup (falling animation)
        CMP  puActive, 1
        JNE  GL_NoPU
        CALL MovePowerup
        GL_NoPU:

        ; Save old ball position, push to trail, then erase old pos
        MOV  AX, ballX
        MOV  oldBallX, AX
        MOV  AX, ballY
        MOV  oldBallY, AX
        ; Push current ball pos into trail BEFORE moving
        MOV  CX, ballX
        MOV  DX, ballY
        CALL EraseTrail         ; erase old trail dots first
        CALL PushTrail          ; record this frame's pos
        CALL EraseBall

        ; Update ball X
        MOV  AX, ballX
        ADD  AX, ballDX
        CMP  AX, 0
        JGE  GL_ChkWallR
        NEG  ballDX
        MOV  AX, 0
        CALL SoundWallBounce    ; left wall
        JMP  GL_WallOK          ; skip right wall check this frame
        GL_ChkWallR:
        MOV  BX, AX
        ADD  BX, 4
        CMP  BX, 320
        JLE  GL_WallOK
        NEG  ballDX
        MOV  AX, 316           ; clamp: ball right edge at pixel 319 (316+4-1=319)
        CALL SoundWallBounce    ; right wall
        GL_WallOK:
        MOV  ballX, AX

        ; Update ball Y (top wall)
        MOV  AX, ballY
        ADD  AX, ballDY
        CMP  AX, 16
        JGE  GL_ChkWallB
        NEG  ballDY
        MOV  AX, 16            ; clamp ball to top of play field
        CALL SoundWallBounce    ; top wall
        GL_ChkWallB:

        ; Check bottom: paddle at y=185
        MOV  BX, AX
        ADD  BX, 4
        CMP  BX, 185
        JGE an
JMP   GL_BallYOK
an:
        ; Check paddle X overlap - FIX: check full ball rect against paddle rect
        ; Ball occupies [ballX .. ballX+3], paddle occupies [paddleX .. paddleX+paddleW-1]
        MOV  CX, paddleX
        MOV  DX, paddleW
        ADD  DX, CX           ; DX = paddleX + paddleW (right edge exclusive)
        ; ballX+4 > paddleX  AND  ballX < paddleX+paddleW
        MOV  BX, ballX
        ADD  BX, 4            ; BX = ballX + 4 (right edge of ball)
        CMP  BX, CX
        JLE  GL_BallMiss      ; FIX: ball right edge <= paddle left = miss (was JL)
        CMP  ballX, DX
        JGE  GL_BallMiss

        ; Paddle HIT: bounce up + sound + glow
        ; AX holds new ballY - commit it NOW before sound calls clobber AX
        MOV  ballY, AX
        NEG  ballDY
        CALL SoundPaddleHit
        CALL TriggerPaddleGlow
        JMP  GL_BallYOK_Skip    ; ballY already committed, skip MOV ballY,AX

        GL_BallMiss:
        ; Ball reached paddle row but missed - immediate life loss
        ; No extra check needed: reaching y>=185 with no paddle hit = life lost
        JMP salsa20
salsa20:
        ; Life lost - sound + erase powerup + reset trail
        CALL SoundLifeLost
        CALL ErasePowerup
        MOV  puActive, 0
        ; FIX: also cancel any active powerup effect on life loss (speed/width reset)
        CMP  puEffect, 1
        JNE  GL_Miss_NoPUEffect
        MOV  puEffect, 0
        MOV  ballSpeedMod, 0
        MOV  ballColorState, 0
        MOV  AX, savedSpeed      ; restore ballSpeed to level base speed
        MOV  ballSpeed, AX
        CMP  wideActive, 1
        JNE  GL_Miss_NoPUEffect
        ; Restore paddle width
        MOV  AL, COL_BLACK
        MOV  CX, paddleX
        MOV  DX, 184
        MOV  SI, paddleW
        MOV  DI, 7
        CALL FRect
        MOV  AX, savedPadW
        MOV  paddleW, AX
        MOV  oldPaddleW, AX
        MOV  wideActive, 0
        CALL DrawPaddlePos
        GL_Miss_NoPUEffect:
        ; Dismiss any active powerup label
        MOV  puMsgActive, 0
        MOV  puMsgTimer, 0
        ; Clear trail on life reset
        MOV  trailX[0], 0
        MOV  trailX[2], 0
        MOV  trailX[4], 0
        MOV  trailY[0], 0
        MOV  trailY[2], 0
        MOV  trailY[4], 0
        MOV  trailHead, 0

        DEC  lives
        CALL DrawHUD
        CMP  lives, 0
        JLE  GL_GameOver

        ; Reset ball - set ballY directly, then skip MOV ballY,AX below
        MOV  ballX, 158
        MOV  ballY, 100
        MOV  oldBallX, 158
        MOV  oldBallY, 100
        ; FIX: always reset to positive DX, negative DY (up+right)
        ; regardless of what direction ball was going when life was lost
        MOV  AX, ballSpeed
        MOV  ballDX, AX       ; positive = rightward
        NEG  AX
        MOV  ballDY, AX       ; negative = upward
        CALL SoundBallLaunch  ; FIX: play launch sound on ball reset after life loss
        JMP  GL_BallYOK_Skip    ; ballY already set to 100, skip MOV ballY,AX

        GL_BallYOK:
        MOV  ballY, AX          ; commit computed ballY (normal path only)
        GL_BallYOK_Skip:

        ; Check brick collisions
        CALL CheckBallBrickCollision

        ; Draw trail behind ball
        CALL DrawTrail

        ; Check if all bricks cleared
        CALL CheckAllBricksCleared
        JNZ  GL_DrawBall
        CALL NextLevel
        ; Check if player just won (beat level 3)
        CMP  gameWon, 1
        JE   GL_WinGame
        ; Ball launch sound for new level
        CALL SoundBallLaunch
        JMP  GL_Frame

        GL_WinGame:
        CALL DrawWinScreen
        CALL SaveScores
        JMP  GL_Exit

        GL_DrawBall:
        CALL DrawBallPos

        ; Speed-based delay
        CALL Delay

        JMP  GL_Frame

    GL_PausedHalt:
        ; Game is paused - just delay and loop (no updates)
        CALL Delay
        JMP  GL_Frame

    GL_GameOver:
        CALL DrawGameOverScreen
        CALL SaveScores
    GL_Exit:

    RestoreAll
    RET
GameLoop ENDP

;============================================================
;  DrawGameOverScreen
;============================================================
DrawGameOverScreen PROC
    SaveAll

    ; Play funeral-style game over tune first
    CALL SoundGameOver

    ; Fade screen to red top-to-bottom (fill lines one at a time)
    PUSH AX
    PUSH CX
    PUSH DX
    PUSH SI
    PUSH DI
    MOV  DX, 0
    DGOS_FadeLoop:
        CMP  DX, 200
        JGE  DGOS_FadeDone
        MOV  AL, COL_RED
        MOV  CX, 0
        MOV  SI, 320
        MOV  DI, 1
        CALL FillRect
        ; Brief delay per line for visible fade effect
        PUSH CX
        MOV  CX, 400
        DGOS_FDly: LOOP DGOS_FDly
        POP  CX
        INC  DX
        JMP  DGOS_FadeLoop
    DGOS_FadeDone:
    POP  DI
    POP  SI
    POP  DX
    POP  CX
    POP  AX

    MOV  AL, COL_BLACK
    CALL ClearScreen13

    MOV  AL, COL_RED
    MOV  CX, 0
    MOV  DX, 0
    MOV  SI, 320
    MOV  DI, 200
    CALL DrawOutRect
    MOV  AL, COL_RED
    MOV  CX, 1
    MOV  DX, 1
    MOV  SI, 318
    MOV  DI, 198
    CALL DrawOutRect

    MOV  AL, COL_DGRAY
    MOV  CX, 60
    MOV  DX, 55
    MOV  SI, 200
    MOV  DI, 90
    CALL FillRect
    MOV  AL, COL_LRED
    MOV  CX, 60
    MOV  DX, 55
    MOV  SI, 200
    MOV  DI, 90
    CALL DrawOutRect
    MOV  AL, COL_LRED
    MOV  CX, 61
    MOV  DX, 56
    MOV  SI, 198
    MOV  DI, 88
    CALL DrawOutRect

    MOV  DH, 8
    MOV  DL, 15
    MOV  BL, COL_LRED
    MOV  SI, OFFSET s_goTitle
    CALL PutStr13

    MOV  DH, 10
    MOV  DL, 10
    MOV  BL, COL_WHITE
    MOV  SI, OFFSET s_goSub
    CALL PutStr13

    MOV  AL, COL_LRED
    MOV  CX, 70
    MOV  DX, 98
    MOV  SI, 180
    MOV  DI, 1
    CALL FillRect

    MOV  DH, 13
    MOV  DL, 12
    MOV  BL, COL_YELLOW
    MOV  SI, OFFSET s_goScore
    CALL PutStr13

    MOV  DH, 13
    MOV  DL, 24
    MOV  BL, COL_WHITE
    CALL PutNameStr

    CALL UpdateScoreDisplay
    MOV  DH, 14
    MOV  DL, 16
    MOV  BL, COL_YELLOW
    MOV  SI, OFFSET scoreBuf
    CALL PutStr13

    MOV  AL, COL_DGRAY
    MOV  CX, 40
    MOV  DX, 175
    MOV  SI, 240
    MOV  DI, 12
    CALL FillRect
    MOV  AL, COL_WHITE
    MOV  CX, 40
    MOV  DX, 175
    MOV  SI, 240
    MOV  DI, 12
    CALL DrawOutRect
    MOV  DH, 22
    MOV  DL, 6
    MOV  BL, COL_WHITE
    MOV  SI, OFFSET s_goBack
    CALL PutStr13

    GO_Wait:
        MOV  AH, 00h
        INT  16h
        CMP  AH, SC_ENTER
        JE   GO_Done
        CMP  AH, SC_ESC
        JNE  GO_Wait
    GO_Done:

    RestoreAll
    RET
DrawGameOverScreen ENDP

;============================================================
;  DrawWinScreen - Show congratulations / win screen
;  Called when player clears all 3 levels
;============================================================
DrawWinScreen PROC
    SaveAll

    MOV  AL, COL_BLACK
    CALL ClearScreen13

    ; Animated flash (gold/white alternating)
    MOV  CX, 4
    DWS_Flash:
        PUSH CX
        MOV  AL, COL_YELLOW
        CALL ClearScreen13
        PUSH CX
        MOV  CX, 5000
        DWS_W1: LOOP DWS_W1
        POP  CX
        MOV  AL, COL_BLACK
        CALL ClearScreen13
        PUSH CX
        MOV  CX, 5000
        DWS_W2: LOOP DWS_W2
        POP  CX
        POP  CX
        LOOP DWS_Flash

    MOV  AL, COL_BLACK
    CALL ClearScreen13

    ; Celebratory color burst: draw random colored dots across screen
    PUSH AX
    PUSH BX
    PUSH CX
    PUSH DX
    PUSH SI
    PUSH DI
    MOV  BX, 80             ; 80 burst particles
    DWSB_Loop:
        CALL RandNext
        MOV  CX, AX
        MOV  AH, 0
        AND  CX, 01FFh       ; X in 0..511, will mod to 0..319
        CALL RandNext
        MOV  DX, AX
        MOV  AH, 0
        AND  DX, 00C7h       ; Y in 0..199
        ; Pick random bright color (1..15)
        CALL RandNext
        AND  AL, 0Fh
        CMP  AL, 0
        JNE  DWSB_NoBlack
        MOV  AL, COL_YELLOW
        DWSB_NoBlack:
        ; Clamp X to 0..315
        CMP  CX, 315
        JLE  DWSB_XOK
        MOV  CX, 150
        DWSB_XOK:
        ; Clamp Y to 18..180
        CMP  DX, 18
        JGE  DWSB_YOK
        MOV  DX, 50
        DWSB_YOK:
        CMP  DX, 180
        JLE  DWSB_YOK2
        MOV  DX, 100
        DWSB_YOK2:
        PUSH BX
        MOV  SI, 3
        MOV  DI, 3
        CALL FillRect
        POP  BX
        DEC  BX
        JNZ  DWSB_Loop
    ; Brief pause to show burst
    MOV  CX, 12000
    DWSB_Wait: LOOP DWSB_Wait
    POP  DI
    POP  SI
    POP  DX
    POP  CX
    POP  BX
    POP  AX

    MOV  AL, COL_BLACK
    CALL ClearScreen13
    MOV  AL, COL_LGREEN
    MOV  CX, 0
    MOV  DX, 0
    MOV  SI, 320
    MOV  DI, 200
    CALL DrawOutRect
    MOV  AL, COL_YELLOW
    MOV  CX, 2
    MOV  DX, 2
    MOV  SI, 316
    MOV  DI, 196
    CALL DrawOutRect
    MOV  AL, COL_LGREEN
    MOV  CX, 4
    MOV  DX, 4
    MOV  SI, 312
    MOV  DI, 192
    CALL DrawOutRect

    ; Center panel (dark blue background)
    MOV  AL, COL_BLUE
    MOV  CX, 50
    MOV  DX, 40
    MOV  SI, 220
    MOV  DI, 120
    CALL FillRect
    MOV  AL, COL_LGREEN
    MOV  CX, 50
    MOV  DX, 40
    MOV  SI, 220
    MOV  DI, 120
    CALL DrawOutRect
    MOV  AL, COL_YELLOW
    MOV  CX, 52
    MOV  DX, 42
    MOV  SI, 216
    MOV  DI, 116
    CALL DrawOutRect

    ; "YOU WIN!" title
    MOV  DH, 6
    MOV  DL, 17
    MOV  BL, COL_YELLOW
    MOV  SI, OFFSET s_winTitle
    CALL PutStr13

    ; Divider line
    MOV  AL, COL_LGREEN
    MOV  CX, 55
    MOV  DX, 62
    MOV  SI, 210
    MOV  DI, 1
    CALL FillRect

    ; "CONGRATULATIONS!" line
    MOV  DH, 9
    MOV  DL, 12
    MOV  BL, COL_LGREEN
    MOV  SI, OFFSET s_winCong
    CALL PutStr13

    ; "All 3 Levels Cleared!"
    MOV  DH, 11
    MOV  DL, 10
    MOV  BL, COL_WHITE
    MOV  SI, OFFSET s_winSub
    CALL PutStr13

    ; Divider line
    MOV  AL, COL_YELLOW
    MOV  CX, 55
    MOV  DX, 102
    MOV  SI, 210
    MOV  DI, 1
    CALL FillRect

    ; "Final Score:" label + player name
    MOV  DH, 14
    MOV  DL, 8
    MOV  BL, COL_YELLOW
    MOV  SI, OFFSET s_winScore
    CALL PutStr13

    MOV  DH, 14
    MOV  DL, 21
    MOV  BL, COL_CYAN
    CALL PutNameStr

    ; Score value
    CALL UpdateScoreDisplay
    MOV  DH, 15
    MOV  DL, 15
    MOV  BL, COL_WHITE
    MOV  SI, OFFSET scoreBuf
    CALL PutStr13

    ; "Press ESC or ENTER" footer bar
    MOV  AL, COL_DGRAY
    MOV  CX, 40
    MOV  DX, 175
    MOV  SI, 240
    MOV  DI, 12
    CALL FillRect
    MOV  AL, COL_LGREEN
    MOV  CX, 40
    MOV  DX, 175
    MOV  SI, 240
    MOV  DI, 12
    CALL DrawOutRect
    MOV  DH, 22
    MOV  DL, 6
    MOV  BL, COL_WHITE
    MOV  SI, OFFSET s_winBack
    CALL PutStr13

    ; Wait for key press
    WIN_Wait:
        MOV  AH, 00h
        INT  16h
        CMP  AH, SC_ENTER
        JE   WIN_Done
        CMP  AH, SC_ESC
        JNE  WIN_Wait
    WIN_Done:

    RestoreAll
    RET
DrawWinScreen ENDP

;============================================================
;============================================================
;  SaveScores - Insert current player into ranked leaderboard
;  then save all 5 entries to SCORES.DAT
;============================================================
SaveScores PROC
    SaveAll

    ;--- Convert score DW to 5-digit ASCII in playerScoreBuf ---
    MOV  AX, score
    MOV  DI, OFFSET playerScoreBuf

    ; Ten-thousands digit
    MOV  BX, 10000
    MOV  DX, 0
    DIV  BX
    ADD  AL, '0'
    MOV  [DI], AL
    INC  DI
    MOV  AX, DX

    ; Thousands digit
    MOV  BX, 1000
    MOV  DX, 0
    DIV  BX
    ADD  AL, '0'
    MOV  [DI], AL
    INC  DI
    MOV  AX, DX

    ; Hundreds digit
    MOV  BX, 100
    MOV  DX, 0
    DIV  BX
    ADD  AL, '0'
    MOV  [DI], AL
    INC  DI
    MOV  AX, DX

    ; Tens digit
    MOV  BX, 10
    MOV  DX, 0
    DIV  BX
    ADD  AL, '0'
    MOV  [DI], AL
    INC  DI
    MOV  AX, DX

    ; Units digit
    ADD  AL, '0'
    MOV  [DI], AL
    INC  DI
    MOV  BYTE PTR [DI], '$'

    ;--- Parse current player score -> CX ---
    MOV  SI, OFFSET playerScoreBuf
    MOV  AX, 0
    SS_PPS1: MOV  BL, [SI]
             CMP  BL, '$'
             JE   SS_PPS1Done
             MOV  BH, 0
             SUB  BL, '0'
             PUSH BX
             MOV  BX, 10
             MUL  BX
             POP  BX
             ADD  AX, BX
             INC  SI
             JMP  SS_PPS1
    SS_PPS1Done:
    MOV  CX, AX            ; CX = player's numeric score

    ;--- Parse slot 1 score -> AX, compare ---
    MOV  SI, OFFSET hs1Score
    MOV  AX, 0
    SS_P1: MOV  BL, [SI]
           CMP  BL, '$'
           JE   SS_P1D
           MOV  BH, 0
           SUB  BL, '0'
           PUSH BX
           MOV  BX, 10
           MUL  BX
           POP  BX
           ADD  AX, BX
           INC  SI
           JMP  SS_P1
    SS_P1D: CMP  CX, AX
            JBE  salsa5         ; FIX: unsigned compare (JBE not JLE)
JMP SS_Ins1
salsa5:
    ;--- Parse slot 2 ---
    MOV  SI, OFFSET hs2Score
    MOV  AX, 0
    SS_P2: MOV  BL, [SI]
           CMP  BL, '$'
           JE   SS_P2D
           MOV  BH, 0
           SUB  BL, '0'
           PUSH BX
           MOV  BX, 10
           MUL  BX
           POP  BX
           ADD  AX, BX
           INC  SI
           JMP  SS_P2
    SS_P2D: CMP  CX, AX
            JA   SS_Ins2        ; FIX: unsigned compare (JA not JG)

    ;--- Parse slot 3 ---
    MOV  SI, OFFSET hs3Score
    MOV  AX, 0
    SS_P3: MOV  BL, [SI]
           CMP  BL, '$'
           JE   SS_P3D
           MOV  BH, 0
           SUB  BL, '0'
           PUSH BX
           MOV  BX, 10
           MUL  BX
           POP  BX
           ADD  AX, BX
           INC  SI
           JMP  SS_P3
    SS_P3D: CMP  CX, AX
            JA   SS_Ins3        ; FIX: unsigned compare

    ;--- Parse slot 4 ---
    MOV  SI, OFFSET hs4Score
    MOV  AX, 0
    SS_P4: MOV  BL, [SI]
           CMP  BL, '$'
           JE   SS_P4D
           MOV  BH, 0
           SUB  BL, '0'
           PUSH BX
           MOV  BX, 10
           MUL  BX
           POP  BX
           ADD  AX, BX
           INC  SI
           JMP  SS_P4
    SS_P4D: CMP  CX, AX
            JA   SS_Ins4        ; FIX: unsigned compare

    ;--- Parse slot 5 ---
    MOV  SI, OFFSET hs5Score
    MOV  AX, 0
    SS_P5: MOV  BL, [SI]
           CMP  BL, '$'
           JE   SS_P5D
           MOV  BH, 0
           SUB  BL, '0'
           PUSH BX
           MOV  BX, 10
           MUL  BX
           POP  BX
           ADD  AX, BX
           INC  SI
           JMP  SS_P5
    SS_P5D: CMP  CX, AX
            JA   SS_Ins5        ; FIX: unsigned compare

    JMP  SS_SaveFile        ; didn't beat any slot

    ;--- Insert at rank 1: shift 4->5, 3->4, 2->3, 1->2, write player->1 ---
    SS_Ins1:
    CALL SS_Mv45
    CALL SS_Mv34
    CALL SS_Mv23
    CALL SS_Mv12
    CALL SS_WrSlot1
    JMP  SS_SaveFile

    SS_Ins2:
    CALL SS_Mv45
    CALL SS_Mv34
    CALL SS_Mv23
    CALL SS_WrSlot2
    JMP  SS_SaveFile

    SS_Ins3:
    CALL SS_Mv45
    CALL SS_Mv34
    CALL SS_WrSlot3
    JMP  SS_SaveFile

    SS_Ins4:
    CALL SS_Mv45
    CALL SS_WrSlot4
    JMP  SS_SaveFile

    SS_Ins5:
    CALL SS_WrSlot5

    ;--- Write all 5 slots to SCORES.DAT ---
    SS_SaveFile:
    MOV  AH, 3Ch
    MOV  CX, 0
    MOV  DX, OFFSET scoresFile
    INT  21h
    JC   SS_Done
    MOV  BX, AX

    MOV  AH, 40h
    MOV  CX, 14
    MOV  DX, OFFSET hs1Name
    INT  21h
    MOV  AH, 40h
    MOV  CX, 6
    MOV  DX, OFFSET hs1Score
    INT  21h

    MOV  AH, 40h
    MOV  CX, 14
    MOV  DX, OFFSET hs2Name
    INT  21h
    MOV  AH, 40h
    MOV  CX, 6
    MOV  DX, OFFSET hs2Score
    INT  21h

    MOV  AH, 40h
    MOV  CX, 14
    MOV  DX, OFFSET hs3Name
    INT  21h
    MOV  AH, 40h
    MOV  CX, 6
    MOV  DX, OFFSET hs3Score
    INT  21h

    MOV  AH, 40h
    MOV  CX, 14
    MOV  DX, OFFSET hs4Name
    INT  21h
    MOV  AH, 40h
    MOV  CX, 6
    MOV  DX, OFFSET hs4Score
    INT  21h

    MOV  AH, 40h
    MOV  CX, 14
    MOV  DX, OFFSET hs5Name
    INT  21h
    MOV  AH, 40h
    MOV  CX, 6
    MOV  DX, OFFSET hs5Score
    INT  21h

    MOV  AH, 3Eh
    INT  21h

    SS_Done:
    RestoreAll
    RET
SaveScores ENDP

;--- Copy slot 1 -> slot 2 ---
SS_Mv12 PROC
    PUSH SI
    PUSH DI
    PUSH CX
    MOV  SI, OFFSET hs1Name
    MOV  DI, OFFSET hs2Name
    MOV  CX, 14
    SM12N: MOV  AL, [SI]
           MOV  [DI], AL
           INC  SI
           INC  DI
           LOOP SM12N
    MOV  SI, OFFSET hs1Score
    MOV  DI, OFFSET hs2Score
    MOV  CX, 6
    SM12S: MOV  AL, [SI]
           MOV  [DI], AL
           INC  SI
           INC  DI
           LOOP SM12S
    POP  CX
    POP  DI
    POP  SI
    RET
SS_Mv12 ENDP

;--- Copy slot 2 -> slot 3 ---
SS_Mv23 PROC
    PUSH SI
    PUSH DI
    PUSH CX
    MOV  SI, OFFSET hs2Name
    MOV  DI, OFFSET hs3Name
    MOV  CX, 14
    SM23N: MOV  AL, [SI]
           MOV  [DI], AL
           INC  SI
           INC  DI
           LOOP SM23N
    MOV  SI, OFFSET hs2Score
    MOV  DI, OFFSET hs3Score
    MOV  CX, 6
    SM23S: MOV  AL, [SI]
           MOV  [DI], AL
           INC  SI
           INC  DI
           LOOP SM23S
    POP  CX
    POP  DI
    POP  SI
    RET
SS_Mv23 ENDP

;--- Copy slot 3 -> slot 4 ---
SS_Mv34 PROC
    PUSH SI
    PUSH DI
    PUSH CX
    MOV  SI, OFFSET hs3Name
    MOV  DI, OFFSET hs4Name
    MOV  CX, 14
    SM34N: MOV  AL, [SI]
           MOV  [DI], AL
           INC  SI
           INC  DI
           LOOP SM34N
    MOV  SI, OFFSET hs3Score
    MOV  DI, OFFSET hs4Score
    MOV  CX, 6
    SM34S: MOV  AL, [SI]
           MOV  [DI], AL
           INC  SI
           INC  DI
           LOOP SM34S
    POP  CX
    POP  DI
    POP  SI
    RET
SS_Mv34 ENDP

;--- Copy slot 4 -> slot 5 ---
SS_Mv45 PROC
    PUSH SI
    PUSH DI
    PUSH CX
    MOV  SI, OFFSET hs4Name
    MOV  DI, OFFSET hs5Name
    MOV  CX, 14
    SM45N: MOV  AL, [SI]
           MOV  [DI], AL
           INC  SI
           INC  DI
           LOOP SM45N
    MOV  SI, OFFSET hs4Score
    MOV  DI, OFFSET hs5Score
    MOV  CX, 6
    SM45S: MOV  AL, [SI]
           MOV  [DI], AL
           INC  SI
           INC  DI
           LOOP SM45S
    POP  CX
    POP  DI
    POP  SI
    RET
SS_Mv45 ENDP

;--- Write player name+score into slot 1 ---
SS_WrSlot1 PROC
    PUSH AX
    PUSH BX
    PUSH CX
    PUSH SI
    PUSH DI
    MOV  SI, OFFSET playerName
    MOV  DI, OFFSET hs1Name
    MOV  AL, nameLen
    MOV  AH, 0
    MOV  CX, AX
    CMP  CX, 13
    JLE  SW1_LenOK
    MOV  CX, 13
    SW1_LenOK:
    PUSH CX
    SW1_NLp: CMP  CX, 0
             JE   SW1_Pad
             MOV  AL, [SI]
             MOV  [DI], AL
             INC  SI
             INC  DI
             DEC  CX
             JMP  SW1_NLp
    SW1_Pad: POP  CX
    MOV  AX, 13
    SUB  AX, CX
    MOV  CX, AX
    SW1_PLp: CMP  CX, 0
             JE   SW1_Dol
             MOV  BYTE PTR [DI], ' '
             INC  DI
             DEC  CX
             JMP  SW1_PLp
    SW1_Dol: MOV  BYTE PTR [DI], '$'
    MOV  SI, OFFSET playerScoreBuf
    MOV  DI, OFFSET hs1Score
    MOV  CX, 6
    SW1_SLp: MOV  AL, [SI]
             MOV  [DI], AL
             INC  SI
             INC  DI
             LOOP SW1_SLp
    POP  DI
    POP  SI
    POP  CX
    POP  BX
    POP  AX
    RET
SS_WrSlot1 ENDP

;--- Write player name+score into slot 2 ---
SS_WrSlot2 PROC
    PUSH AX
    PUSH BX
    PUSH CX
    PUSH SI
    PUSH DI
    MOV  SI, OFFSET playerName
    MOV  DI, OFFSET hs2Name
    MOV  AL, nameLen
    MOV  AH, 0
    MOV  CX, AX
    CMP  CX, 13
    JLE  SW2_LenOK
    MOV  CX, 13
    SW2_LenOK:
    PUSH CX
    SW2_NLp: CMP  CX, 0
             JE   SW2_Pad
             MOV  AL, [SI]
             MOV  [DI], AL
             INC  SI
             INC  DI
             DEC  CX
             JMP  SW2_NLp
    SW2_Pad: POP  CX
    MOV  AX, 13
    SUB  AX, CX
    MOV  CX, AX
    SW2_PLp: CMP  CX, 0
             JE   SW2_Dol
             MOV  BYTE PTR [DI], ' '
             INC  DI
             DEC  CX
             JMP  SW2_PLp
    SW2_Dol: MOV  BYTE PTR [DI], '$'
    MOV  SI, OFFSET playerScoreBuf
    MOV  DI, OFFSET hs2Score
    MOV  CX, 6
    SW2_SLp: MOV  AL, [SI]
             MOV  [DI], AL
             INC  SI
             INC  DI
             LOOP SW2_SLp
    POP  DI
    POP  SI
    POP  CX
    POP  BX
    POP  AX
    RET
SS_WrSlot2 ENDP

;--- Write player name+score into slot 3 ---
SS_WrSlot3 PROC
    PUSH AX
    PUSH BX
    PUSH CX
    PUSH SI
    PUSH DI
    MOV  SI, OFFSET playerName
    MOV  DI, OFFSET hs3Name
    MOV  AL, nameLen
    MOV  AH, 0
    MOV  CX, AX
    CMP  CX, 13
    JLE  SW3_LenOK
    MOV  CX, 13
    SW3_LenOK:
    PUSH CX
    SW3_NLp: CMP  CX, 0
             JE   SW3_Pad
             MOV  AL, [SI]
             MOV  [DI], AL
             INC  SI
             INC  DI
             DEC  CX
             JMP  SW3_NLp
    SW3_Pad: POP  CX
    MOV  AX, 13
    SUB  AX, CX
    MOV  CX, AX
    SW3_PLp: CMP  CX, 0
             JE   SW3_Dol
             MOV  BYTE PTR [DI], ' '
             INC  DI
             DEC  CX
             JMP  SW3_PLp
    SW3_Dol: MOV  BYTE PTR [DI], '$'
    MOV  SI, OFFSET playerScoreBuf
    MOV  DI, OFFSET hs3Score
    MOV  CX, 6
    SW3_SLp: MOV  AL, [SI]
             MOV  [DI], AL
             INC  SI
             INC  DI
             LOOP SW3_SLp
    POP  DI
    POP  SI
    POP  CX
    POP  BX
    POP  AX
    RET
SS_WrSlot3 ENDP

;--- Write player name+score into slot 4 ---
SS_WrSlot4 PROC
    PUSH AX
    PUSH BX
    PUSH CX
    PUSH SI
    PUSH DI
    MOV  SI, OFFSET playerName
    MOV  DI, OFFSET hs4Name
    MOV  AL, nameLen
    MOV  AH, 0
    MOV  CX, AX
    CMP  CX, 13
    JLE  SW4_LenOK
    MOV  CX, 13
    SW4_LenOK:
    PUSH CX
    SW4_NLp: CMP  CX, 0
             JE   SW4_Pad
             MOV  AL, [SI]
             MOV  [DI], AL
             INC  SI
             INC  DI
             DEC  CX
             JMP  SW4_NLp
    SW4_Pad: POP  CX
    MOV  AX, 13
    SUB  AX, CX
    MOV  CX, AX
    SW4_PLp: CMP  CX, 0
             JE   SW4_Dol
             MOV  BYTE PTR [DI], ' '
             INC  DI
             DEC  CX
             JMP  SW4_PLp
    SW4_Dol: MOV  BYTE PTR [DI], '$'
    MOV  SI, OFFSET playerScoreBuf
    MOV  DI, OFFSET hs4Score
    MOV  CX, 6
    SW4_SLp: MOV  AL, [SI]
             MOV  [DI], AL
             INC  SI
             INC  DI
             LOOP SW4_SLp
    POP  DI
    POP  SI
    POP  CX
    POP  BX
    POP  AX
    RET
SS_WrSlot4 ENDP

;--- Write player name+score into slot 5 ---
SS_WrSlot5 PROC
    PUSH AX
    PUSH BX
    PUSH CX
    PUSH SI
    PUSH DI
    MOV  SI, OFFSET playerName
    MOV  DI, OFFSET hs5Name
    MOV  AL, nameLen
    MOV  AH, 0
    MOV  CX, AX
    CMP  CX, 13
    JLE  SW5_LenOK
    MOV  CX, 13
    SW5_LenOK:
    PUSH CX
    SW5_NLp: CMP  CX, 0
             JE   SW5_Pad
             MOV  AL, [SI]
             MOV  [DI], AL
             INC  SI
             INC  DI
             DEC  CX
             JMP  SW5_NLp
    SW5_Pad: POP  CX
    MOV  AX, 13
    SUB  AX, CX
    MOV  CX, AX
    SW5_PLp: CMP  CX, 0
             JE   SW5_Dol
             MOV  BYTE PTR [DI], ' '
             INC  DI
             DEC  CX
             JMP  SW5_PLp
    SW5_Dol: MOV  BYTE PTR [DI], '$'
    MOV  SI, OFFSET playerScoreBuf
    MOV  DI, OFFSET hs5Score
    MOV  CX, 6
    SW5_SLp: MOV  AL, [SI]
             MOV  [DI], AL
             INC  SI
             INC  DI
             LOOP SW5_SLp
    POP  DI
    POP  SI
    POP  CX
    POP  BX
    POP  AX
    RET
SS_WrSlot5 ENDP

;============================================================
;  LoadScores - Load high score table from SCORES.DAT
;  Uses INT 21h: AH=3Dh open, AH=3Fh read, AH=3Eh close.
;  If file does not exist (carry set on open), keep defaults.
;============================================================
LoadScores PROC
    SaveAll

    ; Open SCORES.DAT read-only (AL=0)
    MOV  AH, 3Dh
    MOV  AL, 0
    MOV  DX, OFFSET scoresFile
    INT  21h
    JC   LS_Done          ; file not found - keep hardcoded defaults
    MOV  BX, AX           ; BX = file handle

    ; Read hs1Name (14 bytes)
    MOV  AH, 3Fh
    MOV  CX, 14
    MOV  DX, OFFSET hs1Name
    INT  21h
    ; Read hs1Score (6 bytes)
    MOV  AH, 3Fh
    MOV  CX, 6
    MOV  DX, OFFSET hs1Score
    INT  21h

    ; Read hs2Name (14 bytes)
    MOV  AH, 3Fh
    MOV  CX, 14
    MOV  DX, OFFSET hs2Name
    INT  21h
    ; Read hs2Score (6 bytes)
    MOV  AH, 3Fh
    MOV  CX, 6
    MOV  DX, OFFSET hs2Score
    INT  21h

    ; Read hs3Name (14 bytes)
    MOV  AH, 3Fh
    MOV  CX, 14
    MOV  DX, OFFSET hs3Name
    INT  21h
    ; Read hs3Score (6 bytes)
    MOV  AH, 3Fh
    MOV  CX, 6
    MOV  DX, OFFSET hs3Score
    INT  21h

    ; Read hs4Name (14 bytes)
    MOV  AH, 3Fh
    MOV  CX, 14
    MOV  DX, OFFSET hs4Name
    INT  21h
    ; Read hs4Score (6 bytes)
    MOV  AH, 3Fh
    MOV  CX, 6
    MOV  DX, OFFSET hs4Score
    INT  21h

    ; Read hs5Name (14 bytes)
    MOV  AH, 3Fh
    MOV  CX, 14
    MOV  DX, OFFSET hs5Name
    INT  21h
    ; Read hs5Score (6 bytes)
    MOV  AH, 3Fh
    MOV  CX, 6
    MOV  DX, OFFSET hs5Score
    INT  21h

    ; Close file
    MOV  AH, 3Eh
    INT  21h

    LS_Done:
    ; Update topName from hs1Name (copy up to '$' or 13 chars)
    PUSH SI
    PUSH DI
    PUSH CX
    MOV  SI, OFFSET hs1Name
    MOV  DI, OFFSET topName
    MOV  CX, 13
    LS_CopyName:
        MOV  AL, [SI]
        CMP  AL, '$'
        JE   LS_CopyNameDone
        CMP  AL, ' '           ; trim trailing spaces: stop at space too if dollar not found
        JE   LS_CopyNameDone
        MOV  [DI], AL
        INC  SI
        INC  DI
        DEC  CX
        JNZ  LS_CopyName
    LS_CopyNameDone:
    MOV  BYTE PTR [DI], '$'
    ; Update topScore from hs1Score (5 digit chars + '$')
    MOV  SI, OFFSET hs1Score
    MOV  DI, OFFSET topScore
    MOV  CX, 6
    LS_CopyScore:
        MOV  AL, [SI]
        MOV  [DI], AL
        INC  SI
        INC  DI
        LOOP LS_CopyScore
    POP  CX
    POP  DI
    POP  SI
    RestoreAll
    RET
LoadScores ENDP

;============================================================
;  MAIN PROGRAM ENTRY
;============================================================
MAIN PROC
    MOV  AX, @DATA
    MOV  DS, AX

    MOV  AX, 0A000h
    MOV  ES, AX

    CALL SetMode13

    ; Init random seed with something non-trivial
    MOV  randSeed, 5A3Dh

    ; Load saved high scores from disk (if file exists)
    CALL LoadScores

    ; SCREEN 1: Splash
    CALL DrawSplash
    CALL WaitAnyKey

    ; SCREEN 2: Name Registration
    CALL NameInput

    MOV  menuSel, 1

    MainMenuLoop:
        CALL MenuNavigate

        CMP  AL, 0
        JNE  MM_Chk1
        JMP  MainMenuLoop
        MM_Chk1:

        CMP  AL, 1
        JNE  MM_Chk2
        JMP  DoStartGame
        MM_Chk2:

        CMP  AL, 2
        JNE  MM_Chk3
        JMP  DoInstructions
        MM_Chk3:

        CMP  AL, 3
        JNE  MM_Chk4
        JMP  DoLeaderboard
        MM_Chk4:

        CMP  AL, 4
        JNE  MM_ChkDone
        JMP  DoExit
        MM_ChkDone:

        JMP  MainMenuLoop

    DoStartGame:
        CALL InitGame
        CALL GameLoop
        MOV  menuSel, 1
        JMP  MainMenuLoop

    DoInstructions:
        CALL DrawInstructions
        CALL InstrWait
        MOV  menuSel, 2
        JMP  MainMenuLoop

    DoLeaderboard:
        CALL DrawLeaderboard
        CALL LeaderWait
        MOV  menuSel, 3
        JMP  MainMenuLoop

    DoExit:
        CALL SetTextMode
        MOV  AX, 4C00h
        INT  21h

MAIN ENDP

END MAIN
