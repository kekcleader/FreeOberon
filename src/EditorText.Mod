MODULE EditorText;
(* Copyright 2017-2025 Arthur Yefimov

This file is part of Free Oberon.

Free Oberon is free software: you can redistribute it and/or modify
it under the terms of the GNU General Public License as published by
the Free Software Foundation, either version 3 of the License, or
(at your option) any later version.

Free Oberon is distributed in the hope that it will be useful,
but WITHOUT ANY WARRANTY; without even the implied warranty of
MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
GNU General Public License for more details.

You should have received a copy of the GNU General Public License
along with Free Oberon.  If not, see <http://www.gnu.org/licenses/>.
*)
IMPORT Config, Func, Files, Strings, Out, Utf8;
(** Free Oberon Editor Oberon Vision object. Part of Free Oberon IDE
    internal code *)
CONST
  lineLen = 256;

  (** Character kinds, see CurCharKind below **)
  other*       = 0;
  eol*         = 1;
  whitespace*  = 2;
  alphanum*    = 3;
  punctuation* = 4;

TYPE
  String* = ARRAY lineLen OF CHAR;

  Line* = POINTER TO LineDesc;
  LineDesc* = RECORD
    s*: String;
    len*: INTEGER; (** Actual amount characters before 0X *)
    lineEndLen*: INTEGER; (** Character count of LF or CRLF (1 or 2),
      or 0 if the line is continued in the next one: a line of a file
      that is longer than `s` is kept in several lines *)
    comLevel*: INTEGER; (** Comment level in start of string *)
    prev*, next*: Line
  END;

  Text* = POINTER TO TextDesc;
  TextDesc* = RECORD
    x*, y*, scrY*: INTEGER; (** Cursor coordinates *)
    first*, last*, cur*: Line; (** First, last and current lines *)
    scrFirst*: Line; (** First line seen on screen *)
    selected*: BOOLEAN; (** Is something selected *)
    selL*, selR*, selT*, selB*: INTEGER; (** Selection left,right,top,bottom *)
    changed*: BOOLEAN;
    newLineCreated*: BOOLEAN; (** TRUE after Enter but before edits/moves *)
    winLineEndings*: BOOLEAN (** True if most lines had CRLF line endings *)
  END;

(** Line **)

PROCEDURE InitLine*(L: Line);
BEGIN L.s[0] := 0X; L.len := 0; L.comLevel := 0; L.prev := NIL; L.next := NIL
END InitLine;

PROCEDURE NewLine*(): Line;
VAR L: Line;
BEGIN NEW(L); InitLine(L) ;
RETURN L END NewLine;

PROCEDURE (L: Line) InsertChar*(ch: CHAR; pos: INTEGER), NEW;
VAR i: INTEGER;
BEGIN
  IF L.len + 1 < LEN(L.s) THEN (*!FIXME*)
    FOR i := L.len TO pos + 1 BY -1 DO L.s[i] := L.s[i - 1] END;
    L.s[pos] := ch;
    IF L.len = LEN(L.s) - 1 THEN L.s[L.len] := 0X
    ELSE INC(L.len); L.s[L.len] := 0X
    END
  END
END InsertChar;

PROCEDURE (L: Line) Delete(start, count: INTEGER), NEW;
VAR i: INTEGER;
BEGIN
  IF count > 0 THEN
    i := start;
    WHILE (i + count <= LEN(L.s)) & (L.s[i + count] # 0X) DO
      L.s[i] := L.s[i + count];
      INC(i)
    END;
    L.s[i] := 0X;
    DEC(L.len, count)
  END
END Delete;

(** Text **)

PROCEDURE InitText*(t: Text);
BEGIN t.cur := NewLine();
  t.first := t.cur; t.last := t.cur;
  t.scrFirst := t.cur;
  t.x := 0; t.y := 0; t.scrY := 0;
  t.selected := FALSE; t.changed := FALSE;
  t.newLineCreated := FALSE; t.winLineEndings := FALSE
END InitText;

PROCEDURE NewText*(): Text;
VAR t: Text;
BEGIN NEW(t); InitText(t) ;
RETURN t END NewText;

PROCEDURE (t: Text) RemoveLine(L: Line), NEW;
BEGIN
  IF L.prev # NIL THEN L.prev.next := L.next END;
  IF L.next # NIL THEN L.next.prev := L.prev END;
  t.changed := TRUE
END RemoveLine;

(** Combine the current line with the next one by attaching it to this one.
    If they do not fit in one line, the current line takes what fits and
    is continued in the next one, see LineDesc.lineEndLen
%RU Объединить текущую строку со следующей, прицепив её к текущей *)
PROCEDURE (t: Text) Combine2Lines, NEW;
VAR i, room: INTEGER;
  L: Line;
BEGIN L := t.cur; ASSERT(L.next # NIL, 101);
  room := LEN(L.s) - 1 - L.len; (* How many characters can be added *)
  IF L.next.len <= room THEN i := 0;
    WHILE i <= L.next.len DO L.s[i + L.len] := L.next.s[i]; INC(i) END;
    INC(L.len, L.next.len); L.lineEndLen := L.next.lineEndLen;
    IF L.next = t.last THEN t.last := L END;
    IF t.scrFirst = L.next THEN t.scrFirst := L; t.scrY := t.y
    ELSIF t.scrY > t.y THEN DEC(t.scrY)
    END;
    t.RemoveLine(L.next)
  ELSE (* Take what fits, the line is continued in the next one *)
    FOR i := 0 TO room - 1 DO L.s[L.len + i] := L.next.s[i] END;
    INC(L.len, room); L.s[L.len] := 0X;
    L.next.Delete(0, room); L.lineEndLen := 0; t.changed := TRUE
  END
END Combine2Lines;

PROCEDURE (t: Text) GetFirstSelLine*(): Line, NEW;
VAR y: INTEGER; L: Line;
BEGIN y := t.y; L := t.cur;
  WHILE y > t.selT DO L := L.prev; DEC(y) END;
  WHILE y < t.selT DO L := L.next; INC(y) END ;
RETURN L END GetFirstSelLine;

PROCEDURE (t: Text) SelectAll*, NEW;
VAR count: INTEGER; L: Line;
BEGIN t.selected := TRUE;
  t.selT := 0; t.selL := 0; t.selB := 0; L := t.first;
  WHILE L.next # NIL DO INC(t.selB); L := L.next END;
  t.selR := L.len
END SelectAll;

(** Puts the cursor in line number `y` (the first line is 0) and scrolls
    the text if the line is not in the window, which is `winH` lines high.
    `y` and `x` are made to fit the text *)
PROCEDURE (t: Text) MoveTo(x, y, winH: INTEGER), NEW;
VAR i, ty: INTEGER; L: Line;
BEGIN L := t.first; ty := 0;
  WHILE (L.next # NIL) & (ty < y) DO L := L.next; INC(ty) END;
  IF x > L.len THEN x := L.len ELSIF x < 0 THEN x := 0 END;
  t.x := x; t.y := ty; t.cur := L;
  IF (ty >= t.scrY + winH) OR (ty < t.scrY) THEN
    i := winH DIV 2;
    WHILE (L.prev # NIL) & (i # 0) DO L := L.prev; DEC(i); DEC(ty) END;
    t.scrFirst := L; t.scrY := ty
  END
END MoveTo;

(** Puts the cursor in line `line` and column `col` of the file, both
    counted from 1 *)
PROCEDURE (t: Text) MoveToLineCol*(line, col, winH: INTEGER), NEW;
VAR tx, ty: INTEGER; L: Line;
BEGIN L := t.first; tx := 0; ty := 0; DEC(line); DEC(col);
  (* `line` and `col` count as in the file, see LineDesc.lineEndLen *)
  WHILE (L.next # NIL) & (line > 0) DO
    IF L.lineEndLen # 0 THEN DEC(line) END;
    L := L.next; INC(ty)
  END;
  WHILE (col >= L.len) & (L.lineEndLen = 0) & (L.next # NIL) DO
    DEC(col, L.len); L := L.next; INC(ty)
  END;
  WHILE (L.s[tx] # 0X) & (col > 0) DO DEC(col); INC(tx) END;
  t.MoveTo(tx, ty, winH)
END MoveToLineCol;

(** Gives the line and the column of the cursor in the file, both counted
    from 1, see LineDesc.lineEndLen *)
PROCEDURE (t: Text) GetLineCol*(VAR line, col: INTEGER), NEW;
VAR L: Line;
BEGIN line := 1; col := 1; L := t.first;
  WHILE L # t.cur DO
    IF L.lineEndLen = 0 THEN INC(col, L.len) ELSE INC(line); col := 1 END;
    L := L.next
  END;
  INC(col, t.x)
END GetLineCol;

PROCEDURE (t: Text) Select*(selL, selR, selT, selB, winH: INTEGER), NEW;
VAR count: INTEGER; L: Line;
BEGIN t.selected := TRUE;
  t.selL := selL; t.selR := selR; t.selT := selT; t.selB := selB;
  t.MoveTo(selR, selB, winH)
END Select;

(** Returns true if at least one whole line is selected,
    but leading spaces may still be unselected *)
PROCEDURE (t: Text) WholeLineSelected*(): BOOLEAN, NEW;
VAR L: Line;
  i: INTEGER;
  res: BOOLEAN;
BEGIN res := FALSE;
  IF t.selected THEN
    IF t.selT # t.selB THEN res := TRUE
    ELSE
      L := t.GetFirstSelLine();
      IF t.selR = L.len THEN
        i := 0;
        WHILE (i # t.selL) & (L.s[i] = ' ') DO INC(i) END;
        IF i = t.selL THEN res := TRUE END
      END
    END
  END ;
RETURN res END WholeLineSelected;

(** TRUE if `L` continues the previous line, see LineDesc.lineEndLen *)
PROCEDURE IsContinuation(L: Line): BOOLEAN;
BEGIN RETURN (L.prev # NIL) & (L.prev.lineEndLen = 0)
END IsContinuation;

(** Removes up to 2 spaces at the start of every selected line, or of
    the current line if nothing is selected *)
PROCEDURE (t: Text) RemoveIndent*, NEW;
VAR L: Line;
  y, endY, n: INTEGER;
BEGIN
  IF t.selected THEN L := t.GetFirstSelLine(); y := t.selT; endY := t.selB;
    IF t.selR = 0 THEN DEC(endY) END
  ELSE L := t.cur; y := t.y; endY := t.y
  END;
  WHILE y <= endY DO n := 0;
    IF ~IsContinuation(L) THEN
      WHILE (n # 2) & (L.s[0] = ' ') DO L.Delete(0, 1); INC(n) END
    END;
    IF n # 0 THEN t.changed := TRUE;
      (* The selection and the cursor move with the text *)
      IF t.selected & (y = t.selT) THEN
        IF t.selL < n THEN t.selL := 0 ELSE DEC(t.selL, n) END
      END;
      IF t.selected & (y = t.selB) THEN
        IF t.selR < n THEN t.selR := 0 ELSE DEC(t.selR, n) END
      END;
      IF y = t.y THEN
        IF t.x < n THEN t.x := 0 ELSE DEC(t.x, n) END
      END
    END;
    L := L.next; INC(y)
  END
END RemoveIndent;

(** Adds 2 spaces at the start of every selected line. A line that is
    empty or has no room for them is left as it is *)
PROCEDURE (t: Text) AddIndent*, NEW;
VAR L: Line;
  y, endY: INTEGER;
BEGIN
  IF t.selected THEN L := t.GetFirstSelLine(); y := t.selT; endY := t.selB;
    IF t.selR = 0 THEN DEC(endY) END;
    WHILE y <= endY DO
      IF (L.len # 0) & (L.len < LEN(L.s) - 2) & ~IsContinuation(L) THEN
        L.InsertChar(' ', 0); L.InsertChar(' ', 0); t.changed := TRUE;
        IF y = t.selT THEN INC(t.selL, 2) END;
        IF y = t.selB THEN INC(t.selR, 2) END;
        IF y = t.y THEN INC(t.x, 2) END
      END;
      L := L.next; INC(y)
    END
  END
END AddIndent;

PROCEDURE (t: Text) DeleteSelection*, NEW;
VAR x0, x, y, room, removed: INTEGER; L0, L: Line;
BEGIN
  IF t.selected THEN
    L := t.GetFirstSelLine();
    L0 := L; y := t.selT;
    WHILE y < t.selB DO L := L.next; INC(y) END;
    room := LEN(L0.s) - 1 - t.selL; (* For the rest of the last line *)
    IF (L = L0) OR (L.len - t.selR <= room) THEN removed := t.selB - t.selT;
      L0.next := L.next;
      IF L.next = NIL THEN t.last := L0
      ELSE L.next.prev := L0 END;

      x0 := t.selL; x := t.selR;
      WHILE L.s[x] # 0X
      DO L0.s[x0] := L.s[x]; INC(x0); INC(x) END;
      L0.s[x0] := 0X; L0.len := x0; L0.lineEndLen := L.lineEndLen
    ELSE (* Take what fits, the line is continued in the last one *)
      removed := t.selB - t.selT - 1;
      FOR x := 0 TO room - 1 DO L0.s[t.selL + x] := L.s[t.selR + x] END;
      L0.len := t.selL + room; L0.s[L0.len] := 0X; L0.lineEndLen := 0;
      L.Delete(0, t.selR + room);
      L0.next := L; L.prev := L0
    END;

    t.cur := L0; t.y := t.selT; t.x := t.selL;
    IF (t.scrY >= t.selT) & (t.scrY <= t.selB) THEN
      t.scrFirst := t.cur; t.scrY := t.y
    ELSIF t.scrY > t.selB THEN DEC(t.scrY, removed)
    END;
    t.selected := FALSE;
    t.changed := TRUE
  END
END DeleteSelection;

PROCEDURE (t: Text) HandleBackspace*, NEW;
BEGIN
  IF t.selected THEN t.DeleteSelection
  ELSIF t.x > 0 THEN
    DEC(t.x); t.cur.Delete(t.x, 1);
    t.changed := TRUE
  ELSIF t.cur.prev # NIL THEN (* Курсор в начале строки и перед ней есть ещё строка *)
    t.cur := t.cur.prev;
    DEC(t.y); t.x := t.cur.len;
    IF t.cur.lineEndLen # 0 THEN t.Combine2Lines; t.changed := TRUE
    ELSE (* The line is continued where the cursor was, see
            LineDesc.lineEndLen: delete the character before that place *)
      t.HandleBackspace
    END
  END
END HandleBackspace;

PROCEDURE (t: Text) HandleDelete*, NEW;
BEGIN
  IF t.selected THEN
    t.DeleteSelection;
    t.selected := FALSE
  ELSE
    (* At the end of a line that is continued in the next one, see
       LineDesc.lineEndLen: bring the continuation here if there is room *)
    WHILE (t.x = t.cur.len) & (t.cur.lineEndLen = 0) & (t.cur.next # NIL) &
          ((t.cur.len < LEN(t.cur.s) - 1) OR (t.cur.next.len = 0))
    DO t.Combine2Lines
    END;
    IF t.x < t.cur.len THEN
      t.cur.Delete(t.x, 1);
      t.changed := TRUE
    ELSIF t.cur.next # NIL THEN (* Cursor at line end & this line is not last *)
      IF t.cur.lineEndLen # 0 THEN t.Combine2Lines
      ELSE t.cur.next.Delete(0, 1) (* The line is full *)
      END;
      t.changed := TRUE
    END
  END
END HandleDelete;

PROCEDURE (t: Text) MaybeRemoveIndent*, NEW;
VAR i: INTEGER;
  L: Line;
BEGIN
  IF t.newLineCreated & (t.x = t.cur.len) THEN
    L := t.cur; i := 0;
    WHILE (L.s[i] # 0X) & (L.s[i] = ' ') DO INC(i) END;
    IF L.s[i] = 0X THEN
      t.x := 0; L.len := 0; L.s[0] := 0X;
      t.changed := TRUE
    END;
    t.newLineCreated := FALSE
  END
END MaybeRemoveIndent;

PROCEDURE (t: Text) HandleEnter*(autoIndent: BOOLEAN), NEW;
VAR L: Line; x, i, spaces, endLen: INTEGER;
BEGIN x := t.x; IF autoIndent THEN t.MaybeRemoveIndent END;
  L := NewLine(); spaces := 0;
  IF t.winLineEndings THEN endLen := 2 ELSE endLen := 1 END;
  L.lineEndLen := endLen;
  IF (t.x = 0) & (t.cur.len # 0) THEN (* Начало непустой строки *)
    IF t.cur.prev # NIL THEN t.cur.prev.next := L END;
    L.next := t.cur; L.prev := t.cur.prev;
    t.cur.prev := L;
    IF t.first = t.cur THEN t.first := L END;
    IF t.scrFirst = t.cur THEN t.scrFirst := L
    ELSIF t.scrY > t.y THEN INC(t.scrY)
    END
  ELSE (* Середина или конец строки *)
    IF t.x = 0 THEN spaces := x END;
    IF autoIndent THEN
      WHILE (spaces < t.cur.len) & (t.cur.s[spaces] = ' ') DO INC(spaces) END;
      (* The indent and the second part of the line must fit *)
      IF spaces > LEN(L.s) - 1 - (t.cur.len - t.x) THEN
        spaces := LEN(L.s) - 1 - (t.cur.len - t.x)
      END;
      FOR i := 0 TO spaces - 1 DO L.s[i] := ' ' END
    END;
    IF t.x < t.cur.len THEN (* Перенести вторую часть строки *)
      FOR i := 0 TO t.cur.len - t.x - 1 DO
        L.s[i + spaces] := t.cur.s[i + t.x]
      END
    END;
    L.len := t.cur.len + spaces - t.x; t.cur.s[t.x] := 0X; t.cur.len := t.x;
    (* The new line break is after the first part *)
    L.lineEndLen := t.cur.lineEndLen; t.cur.lineEndLen := endLen;
    IF t.cur.next # NIL THEN t.cur.next.prev := L END;
    L.next := t.cur.next; L.prev := t.cur; t.cur.next := L;
    IF t.last = t.cur THEN t.last := L END;
    IF t.scrY > t.y THEN INC(t.scrY) END;
    t.cur := L
  END;
  t.x := spaces; INC(t.y); t.newLineCreated := TRUE; t.changed := TRUE
END HandleEnter;

(** Puts `ch` in front of the continuation of the current line, which is
    full. The continuation is the next line, or a new line if there is
    none or it is full too, see LineDesc.lineEndLen *)
PROCEDURE (t: Text) PushToNextLine(ch: CHAR), NEW;
VAR L, N: Line;
BEGIN L := t.cur;
  IF (L.lineEndLen = 0) & (L.next # NIL) & (L.next.len < LEN(L.s) - 1) THEN
    L.next.InsertChar(ch, 0)
  ELSE N := NewLine(); N.s[0] := ch; N.s[1] := 0X; N.len := 1;
    N.lineEndLen := L.lineEndLen; L.lineEndLen := 0;
    IF L.next # NIL THEN L.next.prev := N END;
    N.next := L.next; N.prev := L; L.next := N;
    IF t.last = L THEN t.last := N END;
    IF t.scrY > t.y THEN INC(t.scrY) END
  END
END PushToNextLine;

PROCEDURE (t: Text) InsertChar*(ch: CHAR), NEW;
VAR last: CHAR;
BEGIN
  t.newLineCreated := FALSE;
  IF t.cur.len < LEN(t.cur.s) - 1 THEN t.cur.InsertChar(ch, t.x); INC(t.x)
  ELSIF t.x = t.cur.len THEN (* At the end of a full line *)
    t.PushToNextLine(ch); t.cur := t.cur.next; t.x := 1; INC(t.y)
  ELSE (* Inside a full line: its last character goes to the next line *)
    DEC(t.cur.len); last := t.cur.s[t.cur.len]; t.cur.s[t.cur.len] := 0X;
    t.PushToNextLine(last); t.cur.InsertChar(ch, t.x); INC(t.x)
  END;
  t.changed := TRUE
END InsertChar;

PROCEDURE (t: Text) Insert*(s: ARRAY OF CHAR; autoIndent: BOOLEAN), NEW;
VAR i: INTEGER;
BEGIN t.newLineCreated := FALSE;
  i := 0;
  WHILE (i < LEN(s)) & (s[i] # 0X) DO
    IF s[i] = 0AX THEN (* Line Feed *)
      t.HandleEnter(autoIndent)
    ELSE
      t.InsertChar(s[i])
    END;
    INC(i)
  END
END Insert;

PROCEDURE (t: Text) Clear*, NEW;
BEGIN t.cur := NewLine(); t.first := t.cur;
  t.last := t.cur; t.scrFirst := t.cur;
  t.x := 0; t.y := 0; t.scrY := 0;
  t.selected := FALSE;
  t.changed := TRUE;
  t.newLineCreated := FALSE
END Clear;

PROCEDURE (t: Text) CopySelection*(VAR buf: ARRAY OF CHAR), NEW;
VAR i, x, len, y: INTEGER; L: Line;
BEGIN
  L := t.GetFirstSelLine();
  y := t.selT; i := 0; x := t.selL;
  WHILE y <= t.selB DO (* TODO Use Dijkstra's loop *)
    IF y = t.selB THEN len := t.selR ELSE len := L.len END;
    WHILE (i < LEN(buf) - 1) & (x < len) DO
      buf[i] := L.s[x]; INC(i); INC(x)
    END;
    IF (y < t.selB) & (L.lineEndLen # 0) & (i < LEN(buf) - 1) THEN
      buf[i] := 0AX; INC(i)
    END;
    L := L.next; INC(y); x := 0
  END;
  buf[i] := 0X
END CopySelection;

PROCEDURE WriteString(VAR r: Files.Rider; IN s: ARRAY OF CHAR);
VAR i: INTEGER;
BEGIN i := 0;
  WHILE (i # LEN(s)) & (s[i] # 0X) DO Files.WriteChar(r, s[i]); INC(i) END
END WriteString;

PROCEDURE WriteLn(VAR r: Files.Rider; writeCr: BOOLEAN);
BEGIN
  IF writeCr THEN Files.WriteChar(r, 0DX) END;
  Files.WriteChar(r, 0AX)
END WriteLn;

PROCEDURE (t: Text) SaveToFile*(fname: ARRAY OF CHAR): BOOLEAN, NEW;
VAR f: Files.File; r: Files.Rider;
  success: BOOLEAN;
  L: Line;
BEGIN success := FALSE;
  Func.FixFname(fname);
  f := Files.New(fname);
  IF f # NIL THEN (*!FIXME error checking is wrong *)
    Files.Set(r, f, 0);
    L := t.first;
    WHILE L # NIL DO
      WriteString(r, L.s);
      IF (L.next # NIL) & (L.lineEndLen # 0) THEN
        WriteLn(r, L.lineEndLen = 2)
      END;
      L := L.next
    END;
    Files.Register(f);
    Files.Close(f);
    t.changed := FALSE;
    success := TRUE
  END ;
RETURN success END SaveToFile;

(** Reads a line of the file into `L`, but does not set L.len.
    `ch` is the character of the file that is read but not yet taken,
    `r.eof` tells if there was one. `more` becomes TRUE if the text has
    one more line after this one, and that may be the rest of the same
    line of the file, see LineDesc.lineEndLen *)
PROCEDURE ReadLine(VAR r: Files.Rider; VAR ch: CHAR; L: Line;
    VAR more: BOOLEAN);
VAR i: INTEGER;
BEGIN i := 0;
  WHILE ~r.eof & (i < LEN(L.s) - 1) & (ch # 0AX) & (ch # 0DX) DO
    L.s[i] := ch; Files.ReadChar(r, ch); INC(i)
  END;
  L.s[i] := 0X; more := ~r.eof;
  IF r.eof THEN L.lineEndLen := 1
  ELSIF ch = 0DX THEN
    L.lineEndLen := 2; (* Assume CRLF (DOS) *)
    Files.ReadChar(r, ch);
    IF ~r.eof & (ch = 0AX) THEN Files.ReadChar(r, ch) (* Skip LF *)
    ELSE Out.String('Bad text file: 0DX without 0AX.'); Out.Ln
    END
  ELSIF ch = 0AX THEN
    L.lineEndLen := 1; (* Assume LF (UNIX) *)
    Files.ReadChar(r, ch)
  ELSE L.lineEndLen := 0 (* The line is full and continues in the next *)
  END
END ReadLine;

PROCEDURE (t: Text) LoadFromFile*(fname: ARRAY OF CHAR): BOOLEAN, NEW;
VAR f: Files.File; r: Files.Rider;
  success, more: BOOLEAN;
  L: Line;
  ch: CHAR;
  lf, crlf: INTEGER; (* Count of CR and CRLF line endings *)
BEGIN success := FALSE; lf := 0; crlf := 0;
  IF fname[0] # 0X THEN
    Func.FixFname(fname);
    f := Files.Old(fname);
    IF f # NIL THEN
      Files.Set(r, f, 0);
      L := NewLine();
      t.first := L; t.cur := L; t.scrFirst := L;
      Files.ReadChar(r, ch); ReadLine(r, ch, L, more);
      L.len := Strings.Length(L.s);
      WHILE more DO
        IF L.lineEndLen = 2 THEN INC(crlf)
        ELSIF L.lineEndLen = 1 THEN INC(lf)
        END;
        L.next := NewLine();
        L.next.prev := L;
        L := L.next;
        ReadLine(r, ch, L, more);
        L.len := Strings.Length(L.s)
      END;
      t.winLineEndings := crlf > lf;
      t.last := L; t.x := 0; t.y := 0; t.scrY := 0;
      t.selected := FALSE;
      Files.Close(f);
      t.changed := FALSE;
      success := TRUE
    END
  END ;
RETURN success END LoadFromFile;

PROCEDURE (t: Text) MoveToPos*(pos, winH: INTEGER), NEW;
CONST pad = 3;
VAR i, centerY: INTEGER; L: Line;
BEGIN L := t.first; t.x := 0; t.y := 0;
  REPEAT
    WHILE (L.s[t.x] # 0X) & (pos > 0) DO DEC(pos); INC(t.x) END;
    IF (L.s[t.x] = 0X) & (pos >= L.lineEndLen) & (L.next # NIL) THEN
      DEC(pos, L.lineEndLen); L := L.next; INC(t.y); t.x := 0
    END
  UNTIL (L.next = NIL) OR (pos = 0);
  IF t.x < L.len THEN INC(t.x) END;
  t.cur := L;

  IF (t.y < t.scrY + pad) OR (t.y >= t.scrY + winH - pad) THEN
    centerY := winH DIV 2; i := centerY;
    WHILE (L.prev # NIL) & (i > 0) DO L := L.prev; DEC(i) END;
    t.scrY := t.y - centerY + i; t.scrFirst := L
  END
END MoveToPos;

PROCEDURE (t: Text) IsEdge*(): BOOLEAN, NEW;
BEGIN
  RETURN (t.x = 0) & (t.y = 0) OR (t.cur = t.last) & (t.x = t.cur.len)
END IsEdge;

PROCEDURE (t: Text) CurCharKind*(): INTEGER, NEW;
VAR c: CHAR; k: INTEGER;
BEGIN
  IF t.x = t.cur.len THEN k := eol
  ELSE c := t.cur.s[t.x];
    IF (c # 0X) & (c <= ' ') THEN k := whitespace
    ELSIF ('0' <= c) & (c <= '9') OR ('a' <= c) & (c <= 'z') OR
          ('A' <= c) & (c <= 'Z') THEN k := alphanum
    ELSIF c <= 0FFX THEN k := punctuation
    ELSE k := other
    END
  END ;
RETURN k END CurCharKind;

PROCEDURE IsSubStr(IN s, where: ARRAY OF CHAR; pos: INTEGER): BOOLEAN;
VAR i: INTEGER;
BEGIN i := 0;
  WHILE (s[i] # 0X) & (s[i] = where[pos]) DO INC(i); INC(pos) END ;
RETURN s[i] = 0X END IsSubStr;

PROCEDURE FindNext*(t: Text; IN find: ARRAY OF CHAR;
    x, y, winH: INTEGER; VAR ok: BOOLEAN);
VAR L: Line;
  i, findLen, barX: INTEGER;
BEGIN findLen := Strings.Length(find); ok := FALSE;
  IF y = t.y THEN L := t.cur
  ELSE L := t.first; i := y;
    WHILE (L.next # NIL) & (i # 0) DO L := L.next; DEC(i) END
  END;
  REPEAT
    barX := L.len - findLen + 1;
    WHILE (x < barX) & ~IsSubStr(find, L.s, x) DO INC(x) END;
    IF x < barX THEN
      t.Select(x, x + findLen, y, y, winH);
      ok := TRUE; L := NIL
    ELSE L := L.next; INC(y); x := 0
    END
  UNTIL L = NIL;
  IF ~ok THEN t.selected := FALSE END
END FindNext;

END EditorText.
