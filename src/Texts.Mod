MODULE Texts; (*JG 21.11.90 / NW 11.7.90 / 24.12.95 / 22.11.10 / 18.11.2014 / 10.1.2019 / AE 05.02.2022*)
(** Module for reading and writing text files.
     A text is kept in the UTF-8 encoding. The lengths and the positions in
    a text are in bytes, not in characters *)
IMPORT Files, IntToStr := Int, Platform, Reals;

CONST
  (** Scanner.class values **)
  Inval*  = 0; (** Invalid symbol *)
  Name*   = 1; (** Name (identifier) s (length len) *)
  String* = 2; (** Literal string s (length len) *)
  Int*    = 3; (** Integer i (decimal or hexadecimal) *)
  Real*   = 4; (** Real number x *)
  Char*   = 6; (** Special character c *)

  (** Op-codes **)
  replace* = 0; insert* = 1; delete* = 2; unmark* = 3;

  (** - **)
  CR = 0DX; LF = 0AX;
  isWindows = Platform.Windows;

TYPE
  Piece = POINTER TO PieceDesc;
  PieceDesc = RECORD
    f: Files.File;
    off, len: INTEGER;
    col: INTEGER; (* Color !FIXME CURRENTLY NOT USED *)
    prev, next: Piece
  END;

  (** Text object *)
  Text* = POINTER TO TextDesc;
  TextDesc* = RECORD
    len*: INTEGER; (** Length of the text file in bytes (not characters!)  *)
    changed*: BOOLEAN; (** TRUE if the text has been changed *)
    trailer: Piece;
    pce: Piece;  (** Cache *)
    org: INTEGER (** Cache *)
  END;

  (** A rider on a text object to read it one character at a time *)
  Reader* = RECORD
    eot*: BOOLEAN; (** TRUE if end of text has been reached *)
    col*: INTEGER; (** Color. Not used *)
    ref: Piece;
    org: INTEGER;
    off: INTEGER;
    low: CHAR; (* Second half of a UTF-16 pair for the next Read, or 0X *)
    rider: Files.Rider
  END;

  (** A rider on a text object to read and parse (scan) it in small pieces *)
  Scanner* = RECORD(Reader)
    nextCh*: CHAR; (** A read-ahead character value *)
    line*: INTEGER; (** Current line number *)
    class*: INTEGER; (** One of the scanner class constants (see above) *)
    i*: INTEGER; (** If class = Int, i = the value of the scanned integer *)
    x*: REAL; (** If class = Real, x = the value of the scanned real number *)
    c*: CHAR; (** If class = Char, c = the value of the scanned character *)
    len*: INTEGER; (** If class = String, len holds the string length *)
    s*: ARRAY 1900 OF CHAR (** If class = String, s holds the string *)
  END;

  (** Buffer of a piece of text
       The idea is to write a piece of text first into a Buffer, and
      thereafter insert or append it to a Text. This is done for reasons of
      efficiency, because the possibly needed rendering of the text, for
      example on a display, can be done once upon insertion of the buffered
      piece of text rather than after generating each character *)
  Buffer* = POINTER TO BufDesc;
  BufDesc* = RECORD
    len*: INTEGER;
    header, last: Piece
  END;

  (** An obeject that is used to write a piece of text in a Buffer *)
  Writer* = RECORD
    buf*: Buffer; (** The Writer's internal buffer *)
    col*: INTEGER; (** Color. Not used *)
    rider: Files.Rider
  END;

VAR TrailerFile: Files.File;

(* -------------------- Filing ------------------------*)

PROCEDURE Trailer(): Piece;
VAR Q: Piece;
BEGIN NEW(Q); Q.f := TrailerFile; Q.off := -1; Q.len := 1; Q.col := -1
RETURN Q END Trailer;

(** Loads text `T` from file via rider `r` attached to the file *)
PROCEDURE Load*(VAR R: Files.Rider; T: Text);
VAR Q, q: Piece;
  f: Files.File;
BEGIN f := Files.Base(R); Q := Trailer();
  NEW(q); q.col := 0;
  q.len := Files.Length(f);
  q.f := f; q.off := 0;
  Q.next := q; q.prev := Q;
  q.next := Q; Q.prev := q;
  T.trailer := Q; T.len := q.len;
  T.changed := FALSE; T.org := -1; T.pce := T.trailer (* Init cache *)
END Load;

(** Initialize Text `T`.
     If `name` is non-empty, open file with name `name` and load it in `T`.
     If `name` is an empty string, create a new empty Text *)
PROCEDURE Open*(T: Text; name: ARRAY OF CHAR);
VAR f: Files.File; R: Files.Rider; Q: Piece;
BEGIN f := Files.Old(name);
  IF f # NIL THEN Files.Set(R, f, 0); Load(R, T)
  ELSE (* Create new text *)
    Q := Trailer(); Q.next := Q; Q.prev := Q; T.trailer := Q; T.len := 0;
    T.changed := FALSE; T.org := -1; T.pce := T.trailer (* Init cache *)
  END
END Open;

(** Write text `T` into a file via rider `r` attached to the file *)
PROCEDURE Store*(VAR W: Files.Rider; T: Text);
VAR p: Piece;
  R: Files.Rider;
  rlen: INTEGER;
  b: BYTE;
BEGIN p := T.trailer.next;
  WHILE p # T.trailer DO
    rlen := p.len; Files.Set(R, p.f, p.off); (* The length is in bytes *)
    WHILE rlen > 0 DO Files.Read(R, b); Files.Write(W, b); DEC(rlen) END;
    p := p.next
  END;
  T.changed := FALSE
END Store;

(** Store text `T` on a storage medium as a file with the given `name` *)
PROCEDURE Close*(T: Text; name: ARRAY OF CHAR);
VAR f: Files.File; w: Files.Rider;
BEGIN f := Files.New(name); Files.Set(w, f, 0);
  Store(w, T); Files.Register(f)
END Close;

(* -------------------- Editing ----------------------- *)

(** Initialize buffer `B` as an empty buffer *)
PROCEDURE OpenBuf*(B: Buffer);
BEGIN NEW(B.header); (* Null piece *)
  B.last := B.header; B.len := 0
  ;B.header.col := -1
END OpenBuf;

PROCEDURE FindPiece(T: Text; pos: INTEGER; VAR org: INTEGER; VAR pce: Piece);
VAR p: Piece; porg: INTEGER;
BEGIN p := T.pce; porg := T.org;
  IF pos >= porg THEN
    WHILE pos >= porg + p.len DO INC(porg, p.len); p := p.next END
  ELSE p := p.prev; DEC(porg, p.len);
    WHILE pos < porg DO p := p.prev; DEC(porg, p.len) END
  END;
  T.pce := p; T.org := porg; (* Update cache *)
  pce := p; org := porg
END FindPiece;

PROCEDURE SplitPiece(p: Piece; off: INTEGER; VAR pr: Piece);
VAR q: Piece;
BEGIN
  IF off > 0 THEN NEW(q);
    q.col := p.col;
    q.len := p.len - off;
    q.f := p.f; q.off := p.off + off;
    p.len := off;
    q.next := p.next; p.next := q;
    q.prev := p; q.next.prev := q;
    pr := q
  ELSE pr := p
  END
END SplitPiece;

(** Adds piece of text `T` from `beg` (inclusive) to `end` (exclusive) to
    the end of buffer `B`.
     If `beg` is before the beginning of the text or `end` is after its
    end, the beginning or the end of the text is meant. If `beg` is not
    less than `end`, nothing is added *)
PROCEDURE Save*(T: Text; beg, end: INTEGER; B: Buffer);
VAR p, q, qb, qe: Piece; org: INTEGER;
BEGIN
  IF beg < 0 THEN beg := 0 END;
  IF end > T.len THEN end := T.len END;
  IF beg < end THEN
    FindPiece(T, beg, org, p);
    NEW(qb); qb^ := p^;
    qb.len := qb.len - (beg - org);
    qb.off := qb.off + (beg - org);
    qe := qb;
    WHILE end > org + p.len DO
      org := org + p.len; p := p.next;
      NEW(q); q^ := p^; qe.next := q; q.prev := qe; qe := q
    END;
    qe.next := NIL; qe.len := qe.len - (org + p.len - end);
    B.last.next := qb; qb.prev := B.last; B.last := qe;
    B.len := B.len + (end - beg)
  END
END Save;

(** Copies the contents of the source buffer `SB` to the
    destination buffer `DB` *)
PROCEDURE Copy*(SB, DB: Buffer);
VAR Q, q, p: Piece;
BEGIN p := SB.header; Q := DB.last;
  WHILE p # SB.last DO p := p.next;
    NEW(q); q^ := p^; Q.next := q; q.prev := Q; Q := q
  END;
  DB.last := Q; DB.len := DB.len + SB.len
END Copy;

(** Inserts the contents of buffer `B` into text `T` at position `pos`.
    The buffer becomes empty.
     If `pos` is before the beginning of the text or after its end, the
    beginning or the end of the text is meant *)
PROCEDURE Insert*(T: Text; pos: INTEGER; B: Buffer);
VAR pl, pr, p, qb, qe: Piece; org, end: INTEGER;
BEGIN
  IF pos < 0 THEN pos := 0 ELSIF pos > T.len THEN pos := T.len END;
  FindPiece(T, pos, org, p); SplitPiece(p, pos - org, pr);
  IF T.org >= org THEN T.org := org - p.prev.len; T.pce := p.prev END;
  pl := pr.prev; qb := B.header.next;
  IF (qb # NIL) & (qb.f = pl.f) & (qb.off = pl.off + pl.len) &
     (qb.col = pl.col)
  THEN INC(pl.len, qb.len); qb := qb.next
  END;
  IF qb # NIL THEN qe := B.last;
    qb.prev := pl; pl.next := qb; qe.next := pr; pr.prev := qe
  END;
  INC(T.len, B.len); end := pos + B.len;
  B.last := B.header; B.last.next := NIL; B.len := 0;
  T.changed := TRUE
END Insert;

(** Appends the contents of buffer `B` into the end of text `T` *)
PROCEDURE Append*(T: Text; B: Buffer);
BEGIN Insert(T, T.len, B)
END Append;

(** Copies a piece of text `T` from position `beg` (inclusive) to
    position `end` (exclusive) to buffer `B` and deletes this piece
    from text `T`. The previous content of `B` is deleted.
     If `beg` is before the beginning of the text or `end` is after its
    end, the beginning or the end of the text is meant. If `beg` is not
    less than `end`, the text is not changed and `B` becomes empty *)
PROCEDURE Delete*(T: Text; beg, end: INTEGER; B: Buffer);
VAR pb, pe, pbr, per: Piece; orgb, orge: INTEGER;
BEGIN
  IF beg < 0 THEN beg := 0 END;
  IF end > T.len THEN end := T.len END;
  IF beg < end THEN
    FindPiece(T, beg, orgb, pb); SplitPiece(pb, beg - orgb, pbr);
    FindPiece(T, end, orge, pe);
    SplitPiece(pe, end - orge, per);
    IF T.org >= orgb THEN (* Adjust cache *)
      T.org := orgb - pb.prev.len; T.pce := pb.prev
    END;
    B.header.next := pbr; B.last := per.prev;
    B.last.next := NIL; B.len := end - beg;
    per.prev := pbr.prev; pbr.prev.next := per;
    T.len := T.len - B.len;
    T.changed := TRUE
  ELSE B.header.next := NIL; B.last := B.header; B.len := 0
  END
END Delete;

(** Changes the color of the piece of `T` at [bef; end) to `col`.
     Does not work *)
PROCEDURE ChangeColor*(T: Text; beg, end: INTEGER; col: INTEGER); (*!FIXME does nothing*)
VAR pb, pe, p: Piece; org: INTEGER;
BEGIN
  IF beg < 0 THEN beg := 0 END;
  IF end > T.len THEN end := T.len END;
  IF beg < end THEN
    FindPiece(T, beg, org, p); SplitPiece(p, beg - org, pb);
    FindPiece(T, end, org, p); SplitPiece(p, end - org, pe);
    p := pb; REPEAT p.col := col; p := p.next UNTIL p = pe;
    T.changed := TRUE
  END
END ChangeColor;

(** Puts in `col` the color of a character in `T` at position `pos` *)
PROCEDURE GetColor*(T: Text; pos: INTEGER; VAR col: INTEGER);
VAR p: Piece; org: INTEGER;
BEGIN
  IF pos < 0 THEN pos := 0 ELSIF pos > T.len THEN pos := T.len END;
  FindPiece(T, pos, org, p); col := p.col
END GetColor;

(* ------------------ Access: Readers ------------------------- *)

(** Initializes Reader `R` by setting it to position `pos` of text `T`.
     If `pos` is before the beginning of the text or after its end, the
    beginning or the end of the text is meant *)
PROCEDURE OpenReader*(VAR R: Reader; T: Text; pos: INTEGER);
VAR p: Piece; org: INTEGER;
BEGIN
  IF pos < 0 THEN pos := 0 ELSIF pos > T.len THEN pos := T.len END;
  FindPiece(T, pos, org, p);
  R.ref := p; R.org := org; R.off := pos - org; R.low := 0X;
  Files.Set(R.rider, p.f, p.off + R.off); R.eot := FALSE
END OpenReader;

(** Reads a character from the text attached the reader `R` and puts it in
    `ch`. Reader `R` is advanced (moved forward) by 1-4 bytes, because the
    encoding is UTF-8.
     A character above U+FFFF is two values of type CHAR, a UTF-16 pair. Its
    first half is put in `ch`, and the next call puts its second half there.
    The reader is advanced by the first of the two calls.
     At the end of the text 0X is put in `ch` and `R.eot` becomes TRUE.
    The same is done by every call after that. *)
PROCEDURE Read*(VAR R: Reader; VAR ch: CHAR);
VAR pos: INTEGER;
BEGIN
  IF R.low # 0X THEN ch := R.low; R.low := 0X
  ELSE R.col := R.ref.col;
    IF R.ref.f = TrailerFile THEN (* The reader stays at the end *)
      ch := 0X; R.eot := TRUE; R.off := 1
    ELSE pos := Files.Pos(R.rider); Files.ReadChar(R.rider, ch);
      IF (0D800X <= ch) & (ch <= 0DBFFX) THEN (* The pair is read whole *)
        Files.ReadChar(R.rider, R.low)
      END;
      INC(R.off, Files.Pos(R.rider) - pos);
      IF R.off >= R.ref.len THEN
        REPEAT (* Pieces that are empty are passed too *)
          R.org := R.org + R.ref.len; R.ref := R.ref.next
        UNTIL R.ref.len # 0;
        R.off := 0; Files.Set(R.rider, R.ref.f, R.ref.off)
      END
    END
  END
END Read;

(** Returns the current position of `R` in bytes (not characters!) *)
PROCEDURE Pos*(VAR R: Reader): INTEGER;
RETURN R.org + R.off END Pos;  

(* ------------------ Access: Scanners (NW) ------------------------- *)

(** Initializes Scanner `S` by setting it to position `pos` of text `T` *)
PROCEDURE OpenScanner*(VAR S: Scanner; T: Text; pos: INTEGER);
BEGIN OpenReader(S, T, pos); S.line := 0; S.nextCh := ' '
END OpenScanner;

(* Reads a number without its sign for Scan and sets S.class, S.i and S.x.
   On entry ch is the first digit of the number, on exit it is the character
   after the number. neg means that there was a minus before the number *)
PROCEDURE ScanNumber(VAR S: Scanner; VAR ch: CHAR; neg: BOOLEAN);
CONST minInt = -7FFFFFFFH - 1;
  numLen = 1024; (* The length of a number is limited by this *)
  expLen = 8; (* So many digits of an exponent are enough to see that
                 the number is too large or is zero *)
VAR num: ARRAY numLen OF CHAR; (* The number in the form that Reals reads *)
  n: INTEGER; (* Number of characters in num *)
  i, d, v: INTEGER;
  x: REAL;
  hex: BOOLEAN; (* There are letters among the digits *)
  ok: BOOLEAN; (* The number is correct and fits in its type *)
BEGIN n := 0; hex := FALSE; ok := TRUE;
  WHILE ch = '0' DO Read(S, ch) END;
  WHILE ('0' <= ch) & (ch <= '9') OR ('A' <= ch) & (ch <= 'F') DO
    IF ch > '9' THEN hex := TRUE END;
    (* Room is left for a point, an exponent and 0X *)
    IF n < numLen - expLen - 4 THEN num[n] := ch; INC(n) ELSE ok := FALSE END;
    Read(S, ch)
  END;
  IF n = 0 THEN num[0] := '0'; n := 1 END;
  IF ch = 'H' THEN (* Hexadecimal integer *)
    Read(S, ch); S.class := Int;
    IF n > 8 THEN ok := FALSE END;
    v := 0; i := 0;
    WHILE ok & (i < n) DO
      IF num[i] <= '9' THEN d := ORD(num[i]) - ORD('0')
      ELSE d := ORD(num[i]) - ORD('A') + 10
      END;
      (* A number from 80000000H on is negative: 0FFFFFFFFH is -1 *)
      IF (i = 7) & (v >= 8000000H) THEN DEC(v, 10000000H) END;
      v := v * 10H + d; INC(i)
    END;
    IF neg & (v # minInt) THEN v := -v END;
    S.i := v
  ELSIF ch = '.' THEN (* Real number *)
    S.class := Real; num[n] := '.'; INC(n); Read(S, ch);
    WHILE ('0' <= ch) & (ch <= '9') DO
      IF n < numLen - expLen - 3 THEN num[n] := ch; INC(n) END;
      Read(S, ch)
    END;
    IF ch = 'E' THEN num[n] := 'E'; INC(n); Read(S, ch);
      IF ch = '-' THEN num[n] := '-'; INC(n); Read(S, ch)
      ELSIF ch = '+' THEN Read(S, ch)
      END;
      IF (ch < '0') OR (ch > '9') THEN ok := FALSE END;
      WHILE ch = '0' DO Read(S, ch) END;
      i := 0;
      WHILE ('0' <= ch) & (ch <= '9') DO
        IF i < expLen THEN num[n] := ch; INC(n); INC(i) END;
        Read(S, ch)
      END;
      IF i = 0 THEN num[n] := '0'; INC(n) END
    END;
    num[n] := 0X;
    IF hex THEN ok := FALSE END;
    IF ok THEN x := Reals.Val(num); ok := Reals.Done;
      IF neg THEN S.x := -x ELSE S.x := x END
    END
  ELSE (* Decimal integer *)
    S.class := Int;
    IF hex THEN ok := FALSE END;
    (* The digits are added to a number that is not positive, because
       the least integer has no positive counterpart *)
    v := 0; i := 0;
    WHILE ok & (i < n) DO d := ORD(num[i]) - ORD('0');
      IF v >= (minInt + d + 9) DIV 10 THEN v := 10 * v - d ELSE ok := FALSE END;
      INC(i)
    END;
    IF ~neg THEN
      IF v = minInt THEN ok := FALSE ELSE v := -v END
    END;
    S.i := v
  END;
  IF ~ok THEN S.class := Inval END
END ScanNumber;

(** Scans the text attached to `S` and reads whatever is in the text. Stores
    the scanned value in `S`. S.class is set to one of the possbile constants
    (see above).
     The options are: an integer (Int), a real value (Real), a string in
    quotes (String), a sequence of non-space characters (Name), a single
    (otherwise unrecognized) character (Char) or an invalid value (Inval, also
    means end of text).
     The integer result is stored in S.i, real -- in S.x, character -- in S.c,
    string -- in S.s (the string) and S.len (the length of the string).
     A number may have a minus before it. A decimal integer consists of
    digits, a hexadecimal integer consists of digits and of letters from A
    to F and has H after it; a hexadecimal integer from 80000000H to
    0FFFFFFFFH is a negative number. A real number is digits, a point,
    digits that may be absent, and an exponent that may be absent: E, a
    sign that may be absent, and digits. The value of a real number is the
    nearest value of type REAL.
     A number that does not fit in its type is an invalid value (Inval), and
    so is a number that is written in a wrong way, for example 1E5 (no
    point) and 12AB (no H). The digits after the first thousand digits of
    a real number are not taken into account.
     The line number in S.line is the line number of the next character that
    is always held in a S.nextCh.
     Call OpenScanner, then Scan, then check the value of S.class *)
PROCEDURE Scan*(VAR S: Scanner);
VAR ch, quot: CHAR;
  neg: BOOLEAN;
  i: INTEGER;
BEGIN ch := S.nextCh; i := 0;
  WHILE (ch # 0X) & (ch <= ' ') DO
    IF ch = LF THEN INC(S.line) END;
    Read(S, ch)
  END;

  IF ('A' <= ch) & (ch <= 'Z') OR ('a' <= ch) & (ch <= 'z') THEN (* Name *)
    REPEAT S.s[i] := ch; INC(i); Read(S, ch)
    UNTIL ((ch < '0') & (ch # '.') OR
           ('9' < ch) & (ch < 'A') OR
           ('Z' < ch) & (ch < 'a') OR
           ('z' < ch)) OR (i = LEN(S.s) - 1);
    S.s[i] := 0X; S.len := i; S.class := Name
  ELSIF (ch = "'") OR (ch = '"') THEN (* String *)
    quot := ch; Read(S, ch);
    WHILE (ch # quot) & (ch >= ' ') & (i # LEN(S.s) - 1) DO
      S.s[i] := ch; INC(i); Read(S, ch)
    END;
    S.s[i] := 0X; S.len := i; Read(S, ch); S.class := String
  ELSE
    IF ch = '-' THEN neg := TRUE; Read(S, ch) ELSE neg := FALSE END;
    IF ('0' <= ch) & (ch <= '9') THEN ScanNumber(S, ch, neg)
    ELSIF neg THEN S.class := Char; S.c := '-'
    ELSIF ch = 0X THEN S.eot := TRUE; S.class := Inval
    ELSE (* Special character *)
      S.class := Char; S.c := ch; Read(S, ch)
    END
  END;
  S.nextCh := ch
END Scan;

(* --------------- Access: Writers (NW) ------------------ *)

(** Initializes Writer `W` by setting it to position `pos` of text `T` *)
PROCEDURE OpenWriter*(VAR W: Writer);
BEGIN NEW(W.buf); OpenBuf(W.buf); W.col := 0;
  Files.Set(W.rider, Files.New(''), 0)
END OpenWriter;

(** Sets the color of the Writer.
     Does not work *)
PROCEDURE SetColor*(VAR W: Writer; col: INTEGER);
BEGIN W.col := col
END SetColor;

(** Writes character `ch` into the internal buffer of Writer `W` *)
PROCEDURE Write*(VAR W: Writer; ch: CHAR);
VAR p: Piece;
  pos, n: INTEGER;
BEGIN p := W.buf.last;
  (* The last piece of the buffer is continued if it ends where the writer
     writes. A piece put in the buffer by Save, Delete or Copy does not *)
  IF (p.col # W.col) OR (p.f # Files.Base(W.rider)) OR
     (p.off + p.len # Files.Pos(W.rider))
  THEN
    NEW(p); p.f := Files.Base(W.rider);
    p.off := Files.Pos(W.rider); p.len := 0;
    p.col := W.col;
    p.next := NIL; W.buf.last.next := p;
    p.prev := W.buf.last; W.buf.last := p
  END;
  pos := Files.Pos(W.rider); Files.WriteChar(W.rider, ch);
  n := Files.Pos(W.rider) - pos; (* Bytes of UTF-8 written, from 0 to 4 *)
  INC(W.buf.last.len, n); INC(W.buf.len, n)
END Write;

(** Writes next line character (or CRLF pair on Windows) into the internal
    buffer of Writer `W` *)
PROCEDURE WriteLn*(VAR W: Writer);
BEGIN IF isWindows THEN Write(W, CR) END; Write(W, LF)
END WriteLn;

(** Writes string `s` into the internal buffer of Writer `W` *)
PROCEDURE WriteString*(VAR W: Writer; s: ARRAY OF CHAR);
VAR i: INTEGER;
BEGIN i := 0;
  WHILE s[i] # 0X DO Write(W, s[i]); INC(i) END
END WriteString;

(** Writes integer `x` into the internal buffer of Writer `W`.
     `n` means the minimum number of characters to write
    (the number gets prefixed with spaces) *)
PROCEDURE WriteInt*(VAR W: Writer; x, n: INTEGER);
VAR i: INTEGER; x0: INTEGER;
  a: ARRAY 10 OF CHAR;
BEGIN
  IF ROR(x, 31) = 1 THEN (* The least integer, -x does not exist *)
    WHILE n > 11 DO Write(W, ' '); DEC(n) END;
    WriteString(W, '-2147483648')
  ELSE i := 0;
    IF x < 0 THEN DEC(n); x0 := -x ELSE x0 := x END;
    REPEAT a[i] := CHR(x0 MOD 10 + ORD('0')); x0 := x0 DIV 10; INC(i)
    UNTIL x0 = 0;
    WHILE n > i DO Write(W, ' '); DEC(n) END;
    IF x < 0 THEN Write(W, '-') END;
    REPEAT DEC(i); Write(W, a[i]) UNTIL i = 0
  END
END WriteInt;

(** Writes `x` as a hexadecimal integer into the internal
    buffer of Writer `W`. *)
PROCEDURE WriteHex*(VAR W: Writer; x: INTEGER);
VAR i: INTEGER; y: INTEGER;
  a: ARRAY 10 OF CHAR;
BEGIN i := 0; Write(W, ' ');
  REPEAT y := x MOD 10H;
    IF y < 10 THEN a[i] := CHR(y + ORD('0')) ELSE a[i] := CHR(y + (ORD('A') - 10)) END;
    x := x DIV 10H; INC(i)
  UNTIL i = 8;
  REPEAT DEC(i); Write(W, a[i]) UNTIL i = 0
END WriteHex;

(** Writes real number `x` into the internal buffer of Writer `W` in an
    exponential form, like 1.5E+00.
     `n` means the minimum number of characters to write
    (the number gets prefixed with spaces). See `Reals.Str` *)
PROCEDURE WriteReal*(VAR W: Writer; x: REAL; n: INTEGER);
VAR s: ARRAY 256 OF CHAR;
BEGIN Reals.Str(x, n, s); WriteString(W, s)
END WriteReal;

(** Writes real number `x` into the internal buffer of Writer `W` in a
    normal form, like 1.50.
     `n` means the minimum number of characters to write
    (the number gets prefixed with spaces)
     `k` means the number of digits after a decimal point.
    See `Reals.StrFix` *)
PROCEDURE WriteRealFix*(VAR W: Writer; x: REAL; n, k: INTEGER);
VAR s: ARRAY 256 OF CHAR;
BEGIN Reals.StrFix(x, n, k, s); WriteString(W, s)
END WriteRealFix;

BEGIN TrailerFile := Files.New('')
END Texts.
