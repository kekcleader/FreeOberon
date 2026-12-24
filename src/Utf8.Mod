MODULE Utf8;
(** Module for UTF-8 manipulation, encoding and decoding *)

TYPE
  CHAR8 = SHORTCHAR;
  SHORTCHAR* = CHAR8;

VAR
  Done-: BOOLEAN; (** TRUE on successful operation, FALSE on error *)

(** Decodes the UTF-8 character that starts at `in[i]`, puts its code in `val`
    and moves `i` past it. Returns FALSE if the byte sequence is not valid.
    The halves of UTF-16 pairs, U+D800..U+DFFF, are not characters *)
PROCEDURE Next(IN in: ARRAY OF SHORTCHAR; VAR i: INTEGER;
    OUT val: INTEGER): BOOLEAN;
VAR n, min: INTEGER; (* Number of continuation bytes; least allowed code *)
BEGIN val := ORD(in[i]); INC(i); n := 0; min := 0;
  IF val >= 80H THEN
    IF val DIV 32 = 6 THEN val := val MOD 32; n := 1; min := 80H
    ELSIF val DIV 16 = 14 THEN val := val MOD 16; n := 2; min := 800H
    ELSIF val DIV 8 = 30 THEN val := val MOD 8; n := 3; min := 10000H
    ELSE RETURN FALSE
    END
  END;
  WHILE n # 0 DO
    IF (i = LEN(in)) OR (ORD(in[i]) DIV 64 # 2) THEN RETURN FALSE END;
    val := val * 64 + ORD(in[i]) MOD 64; INC(i); DEC(n)
  END;
  RETURN (min <= val) & (val <= 10FFFFH) & (val DIV 800H # 1BH)
END Next;

(** Convert UTF-8 string `in` to a UTF-16 string `out`.
     Done is set to FALSE if `out` is too short (then it holds the characters
    that fit) or if `in` is not valid UTF-8 (then its bytes are copied to `out`
    without conversion) *)
PROCEDURE Decode*(IN in: ARRAY OF SHORTCHAR; OUT out: ARRAY OF CHAR);
VAR i, j, val, lim: INTEGER;
BEGIN Done := TRUE; i := 0; j := 0; lim := LEN(out) - 1;
  WHILE Done & (i < LEN(in)) & (in[i] # 0X) & (j < lim) DO
    IF ~Next(in, i, val) THEN Done := FALSE; i := 0; j := 0;
      WHILE (i < LEN(in)) & (in[i] # 0X) & (j < lim) DO
        out[j] := in[i]; INC(i); INC(j)
      END
    ELSIF val < 10000H THEN out[j] := CHR(val); INC(j)
    ELSIF j < lim - 1 THEN DEC(val, 10000H);
      out[j] := CHR(0D800H + val DIV 400H); INC(j);
      out[j] := CHR(0DC00H + val MOD 400H); INC(j)
    ELSE Done := FALSE
    END
  END;
  out[j] := 0X;
  IF (i < LEN(in)) & (in[i] # 0X) THEN Done := FALSE END
END Decode;

(** Converts at most `inLen` first characters of UTF-16 string `in` to a
    UTF-8 string `out` and sets `outLen` to the number of bytes put in `out`,
    not counting the 0X at the end. If `inLen` < 0, the whole string is
    converted.
     Done is set to FALSE if `out` is too short (then it holds the characters
    that fit) or if `in` has a half of a UTF-16 pair without the other half
    (then U+FFFD is put instead of it) *)
PROCEDURE EncodeEx*(IN in: ARRAY OF CHAR; inLen: INTEGER;
    OUT out: ARRAY OF SHORTCHAR; OUT outLen: INTEGER);
VAR i, j, val, lim: INTEGER;
  valid: BOOLEAN; (* FALSE if a half of a pair had no other half *)
BEGIN Done := TRUE; valid := TRUE; i := 0; j := 0; lim := LEN(out) - 1;
  IF inLen < 0 THEN inLen := LEN(in) END;
  WHILE Done & (i # inLen) & (in[i] # 0X) & (j < lim) DO
    val := ORD(in[i]); INC(i);
    IF val DIV 800H = 1BH THEN (* A half of a UTF-16 pair *)
      IF (val < 0DC00H) & (i # inLen) & (ORD(in[i]) DIV 400H = 37H) THEN
        val := (val MOD 400H) * 400H + ORD(in[i]) MOD 400H + 10000H; INC(i)
      ELSE val := 0FFFDH; valid := FALSE
      END
    END;
    IF val < 128 THEN
      out[j] := SHORT(CHR(val)); INC(j)
    ELSIF (val < 2048) & (j < lim - 1) THEN
      out[j] := SHORT(CHR(val DIV 64 + 192)); INC(j);
      out[j] := SHORT(CHR(val MOD 64 + 128)); INC(j)
    ELSIF (val >= 10000H) & (j < lim - 3) THEN
      out[j] := SHORT(CHR(val DIV 40000H + 240)); INC(j);
      out[j] := SHORT(CHR(val DIV 4096 MOD 64 + 128)); INC(j);
      out[j] := SHORT(CHR(val DIV 64 MOD 64 + 128)); INC(j);
      out[j] := SHORT(CHR(val MOD 64 + 128)); INC(j)
    ELSIF (val < 10000H) & (j < lim - 2) THEN
      out[j] := SHORT(CHR(val DIV 4096 + 224)); INC(j); 
      out[j] := SHORT(CHR(val DIV 64 MOD 64 + 128)); INC(j);
      out[j] := SHORT(CHR(val MOD 64 + 128)); INC(j)
    ELSE Done := FALSE
    END
  END;
  out[j] := 0X; outLen := j;
  IF ~valid OR (i # inLen) & (in[i] # 0X) THEN Done := FALSE END
END EncodeEx;

(** Converts UTF-16 string `in` to a UTF-8 string `out`.
     Done is set to FALSE in the same cases as in EncodeEx *)
PROCEDURE Encode*(IN in: ARRAY OF CHAR; OUT out: ARRAY OF SHORTCHAR);
VAR n: INTEGER;
BEGIN EncodeEx(in, -1, out, n)
END Encode;

(** Converts the first UTF-8-encoded character from `s` to an UTF-16
    character and returns it *)
PROCEDURE DecodeChar*(IN s: ARRAY OF (*!FIXME SHORT?*)CHAR): CHAR;
VAR i, x, c: INTEGER;
BEGIN c := ORD(s[0]);
  IF c > 80H THEN x := ORD(s[1]) MOD 64; (* Not 1 byte *)
    IF c DIV 32 = 6 THEN (* 2 bytes *)
      c := c MOD 32 * 64 + x
    ELSIF c DIV 16 = 14 THEN (* 3 bytes *)
      c := (c MOD 16 * 64 + x) * 64 + ORD(s[2]) MOD 64
    ELSIF c DIV 8 = 30 THEN (* 4 bytes *)
      c := ((c MOD 8 * 64 + x) * 64 + ORD(s[2]) MOD 64) * 64 + ORD(s[3]) MOD 64
    ELSE c := 0
    END
  END ;
RETURN CHR(c) END DecodeChar;

(** Converts a single UTF-16 character `c` to an UTF-8 string `s` and
    puts in `len` the number of generated bytes.
     A half of a UTF-16 pair is not a character: it gives U+FFFD, and Done
    is set to FALSE. Use EncodeEx for strings that may have pairs *)
PROCEDURE EncodeChar*(c: CHAR; OUT s: ARRAY OF SHORTCHAR; OUT len: INTEGER);
VAR q: ARRAY 1 OF CHAR;
BEGIN q[0] := c; EncodeEx(q, 1, s, len)
END EncodeChar;

(** Returns a SHORTCHAR character value with the given ordinal value.
     This is essentially CHR(n) if it would return a SHORTCHAR *)
PROCEDURE ShortChr*(n: INTEGER): SHORTCHAR;
BEGIN RETURN SHORT(CHR(n)) END ShortChr;

(** Converts a CHAR value `c` to a SHORTCHAR value (may truncate it)
    and returns it *)
PROCEDURE Short*(c: CHAR): SHORTCHAR;
BEGIN RETURN SHORT(c) END Short;

(** Converts a SHORTCHAR value `c` to a CHAR value and returns it *)
PROCEDURE Long*(c: SHORTCHAR): CHAR;
BEGIN RETURN LONG(c) END Long;

END Utf8.
