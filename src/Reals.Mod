MODULE Reals;
(** Module for REAL and LONGREAL conversion from and to a string.
     The conversions are exact. A number is written as its exact value
    rounded to the wanted number of digits, where a half is rounded away
    from zero. A string gives the number that is the nearest to the value
    written in the string.
%RU Модуль для преобразования REAL и LONGREAL из строки и в строку.
     Преобразования точны. Число записывается как его точное значение,
    округлённое до нужного количества цифр, причём половина округляется
    в сторону от нуля. Строка даёт число, ближайшее к значению, которое
    в ней записано. *)
IMPORT SYSTEM;

CONST
  (* A long number consists of digits in this base *)
  base = 1000000000;
  baseDigits = 9; (* Number of decimal digits in a digit of a long number *)

  (* The greatest number of decimal digits that are kept.
      The exact value of a LONGREAL has at most 767 significant digits, and
     the same number of digits of a string is enough to tell which LONGREAL
     is the nearest to the value written in it *)
  maxDigits = 800;

  (* A string with a value below 10^minPower gives zero, and a string with
     a value of 10^maxPower or above gives infinity. The least positive
     LONGREAL is about 4.9E-324 and the greatest one is about 1.8E308 *)
  minPower = -345;
  maxPower = 310;

  (* Number of digits of a long number. The longest number appears in LongVal,
     it has maxDigits + 1 - minPower decimal digits after the decimal point,
     up to 8 digits that make this number a multiple of baseDigits, and up
     to 3 digits of a long number before the decimal point *)
  maxLen = (maxDigits + 1 - minPower + 8) DIV baseDigits + 3;

  two29 = 20000000H; (* 2^29 *)
  two52 = 10000000000000L; (* 2^52 *)
  five13 = 1220703125; (* 5^13, the greatest power of 5 in INTEGER *)

TYPE
  SHORTINT = SYSTEM.INT16;
  INTEGER = SYSTEM.INT32;
  HUGEINT = SYSTEM.INT64;
  REAL = SYSTEM.REAL32;
  CHAR = SYSTEM.CHAR16;

  LONGREAL* = SYSTEM.REAL64; (** 64-bit long real number
%RU                              64-битное длинное вещественное число *)

  (* Long number, a natural number of any length *)
  Long = RECORD
    len: INTEGER; (* Number of digits in use, 0 for the number zero *)
    (* Digits in base `base`, the least significant one is the first.
       If len > 0, then d[len - 1] # 0 *)
    d: ARRAY maxLen OF INTEGER
  END;

  (* Decimal digits of a number, the most significant one is the first *)
  Digits = ARRAY maxDigits + 1 OF CHAR;

VAR Done-: BOOLEAN; (** Indicates the success of the last procedure call
%RU                     Означает успешность последнего вызова процедуры *)

(* Long numbers *)

(* Multiplies a by k, 0 < k < 2^31 *)
PROCEDURE Mul(VAR a: Long; k: INTEGER);
VAR i: INTEGER;
  x: HUGEINT;
BEGIN x := 0; i := 0;
  WHILE i < a.len DO x := LONG(a.d[i]) * k + x;
    a.d[i] := SHORT(x MOD base); x := x DIV base; INC(i)
  END;
  WHILE x # 0 DO
    a.d[a.len] := SHORT(x MOD base); x := x DIV base; INC(a.len)
  END
END Mul;

(* Divides a by k, 0 < k <= 2^29. Sets rest to TRUE if there is a remainder *)
PROCEDURE Div(VAR a: Long; k: INTEGER; VAR rest: BOOLEAN);
VAR i: INTEGER;
  x: HUGEINT;
BEGIN x := 0; i := a.len;
  WHILE i > 0 DO DEC(i); x := x * base + a.d[i];
    a.d[i] := SHORT(x DIV k); x := x MOD k
  END;
  IF x # 0 THEN rest := TRUE END;
  WHILE (a.len > 0) & (a.d[a.len - 1] = 0) DO DEC(a.len) END
END Div;

(* Returns 2^n, 0 <= n <= 62 *)
PROCEDURE Power2(n: INTEGER): HUGEINT;
VAR x: HUGEINT;
BEGIN x := 1; WHILE n > 0 DO x := x * 2; DEC(n) END;
  RETURN x
END Power2;

(* From a string to a number *)

(* Returns TRUE if s[i] is a decimal digit *)
PROCEDURE IsDigit(IN s: ARRAY OF CHAR; i: INTEGER): BOOLEAN;
BEGIN RETURN (i < LEN(s)) & ('0' <= s[i]) & (s[i] <= '9')
END IsDigit;

(* Reads the number written in s.
    Its value is the integer with decimal digits d[0], ..., d[nd - 1]
   multiplied by 10^power. If nd # 0, then d[0] # '0'. If nd = 0, the value
   is zero. neg is TRUE if there is a minus.
    Returns FALSE if s is not a number *)
PROCEDURE Scan(IN s: ARRAY OF CHAR; VAR neg: BOOLEAN; VAR d: Digits;
  VAR nd, power: INTEGER): BOOLEAN;
VAR i, e: INTEGER;
  ok, negE: BOOLEAN;
  rest: BOOLEAN; (* A digit that is not '0' was not put in d *)
BEGIN i := 0; nd := 0; power := 0; rest := FALSE;
  neg := s[0] = '-'; IF neg THEN i := 1 END;
  ok := IsDigit(s, i);
  WHILE IsDigit(s, i) DO
    IF (nd # 0) OR (s[i] # '0') THEN
      IF nd < maxDigits THEN d[nd] := s[i]; INC(nd)
      ELSE INC(power); rest := rest OR (s[i] # '0')
      END
    END;
    INC(i)
  END;
  IF ok & (i < LEN(s)) & (s[i] = '.') THEN INC(i);
    WHILE IsDigit(s, i) DO
      IF (nd = 0) & (s[i] = '0') THEN DEC(power)
      ELSIF nd < maxDigits THEN d[nd] := s[i]; INC(nd); DEC(power)
      ELSE rest := rest OR (s[i] # '0')
      END;
      INC(i)
    END
  END;
  IF ok & (i < LEN(s)) & ((s[i] = 'E') OR (s[i] = 'e') OR (s[i] = 'D')) THEN
    INC(i); negE := FALSE;
    IF (i < LEN(s)) & (s[i] = '-') THEN negE := TRUE; INC(i)
    ELSIF (i < LEN(s)) & (s[i] = '+') THEN INC(i)
    END;
    ok := IsDigit(s, i); e := 0;
    WHILE IsDigit(s, i) DO
      (* A greater e changes nothing and would not fit in INTEGER *)
      IF e < 100000 THEN e := e * 10 + ORD(s[i]) - ORD('0') END;
      INC(i)
    END;
    IF negE THEN DEC(power, e) ELSE INC(power, e) END
  END;
  IF rest THEN (* Stands for all digits that were not put in d *)
    d[nd] := '1'; INC(nd); DEC(power)
  END;
  RETURN ok & ((i = LEN(s)) OR (s[i] = 0X))
END Scan;

(* Reads the number written in s and rounds it to the nearest number that
   has `bits` binary digits. Half of the last digit is rounded so that
   the last digit is even.
    If m >= 2^(bits - 1), the number is m * 2^(e - bits + 1), and
   minE <= e <= maxE. Otherwise e = minE, and the number is
   m * 2^(minE - bits + 1), it is zero or a number with less digits that
   is too close to zero to have all `bits` digits.
    If the number is too large, sets Done to FALSE, m to 2^(bits - 1) and e
   to maxE + 1. If s is not a number, sets Done to FALSE and m to 0 *)
PROCEDURE Parse(IN s: ARRAY OF CHAR; bits, minE, maxE: INTEGER;
  VAR neg: BOOLEAN; VAR m: HUGEINT; VAR e: INTEGER);
VAR d: Digits;
  a: Long;
  nd, power, total, from, i, j, v, c, drop: INTEGER;
  point: INTEGER; (* Number of digits of `a` after the decimal point *)
  shift: INTEGER; (* The number is a * 2^shift *)
  int: HUGEINT; (* Integer part of `a` *)
  intBits: INTEGER; (* Number of binary digits of `int` *)
  unit, x: HUGEINT;
  rest: BOOLEAN; (* The number is greater than what is used for it *)
BEGIN m := 0; e := minE; Done := Scan(s, neg, d, nd, power);
  IF ~Done THEN neg := FALSE
  ELSIF nd = 0 THEN (* Zero *)
  ELSIF nd + power > maxPower THEN
    m := Power2(bits - 1); e := maxE + 1; Done := FALSE
  ELSIF nd + power >= minPower THEN
    (* Decimal digits d and then `total - nd` zeros are put in `a` so that
       the decimal point is between two digits of `a` *)
    IF power >= 0 THEN total := nd + power; point := 0
    ELSE total := nd + (baseDigits - 1) - (-power - 1) MOD baseDigits;
      point := (total - nd - power) DIV baseDigits
    END;
    a.len := 0; j := total;
    WHILE j > 0 DO from := j - baseDigits; IF from < 0 THEN from := 0 END;
      v := 0; i := from;
      WHILE i < j DO v := v * 10;
        IF i < nd THEN INC(v, ORD(d[i]) - ORD('0')) END;
        INC(i)
      END;
      a.d[a.len] := v; INC(a.len); j := from
    END;

    (* `a` is multiplied or divided by powers of 2 until its integer part
       has 54 binary digits. Then the digits of the wanted number and one
       more digit are there *)
    shift := 0; rest := FALSE;
    REPEAT
      IF a.len - point > 3 THEN c := -29 (* int >= 10^27 > 2^89 *)
      ELSIF a.len - point = 3 THEN c := -6 (* int >= 10^18 > 2^59 *)
      ELSE int := 0;
        IF a.len - point = 2 THEN int := LONG(a.d[point + 1]) * base END;
        IF a.len - point >= 1 THEN int := int + a.d[point] END;
        intBits := 0; x := int;
        WHILE x # 0 DO x := x DIV 2; INC(intBits) END;
        c := 54 - intBits; IF c > 29 THEN c := 29 END
      END;
      IF c > 0 THEN Mul(a, ASH(1, c))
      ELSIF c < 0 THEN Div(a, ASH(1, -c), rest)
      END;
      DEC(shift, c)
    UNTIL c = 0;
    i := 0;
    WHILE (i < point) & (i < a.len) DO
      IF a.d[i] # 0 THEN rest := TRUE END;
      INC(i)
    END;

    (* The number is in the range from int * 2^shift to (int + 1) * 2^shift
       and is equal to the former if rest is FALSE. Now `drop` last digits
       of int are rounded off *)
    e := 53 + shift; drop := 54 - bits;
    IF e < minE THEN INC(drop, minE - e); e := minE END;
    IF drop <= 62 THEN unit := Power2(drop); m := int DIV unit;
      x := int MOD unit * 2;
      IF (x > unit) OR (x = unit) & (rest OR ODD(m)) THEN INC(m) END
    END;
    IF m = Power2(bits) THEN m := m DIV 2; INC(e) END;
    IF e > maxE THEN m := Power2(bits - 1); e := maxE + 1; Done := FALSE END
  END
END Parse;

(** Returns a long real number converted from string `s`.
     Format: ["-"] digit {digit} ["." {digit}] [("E" | "e" | "D") ["+" | "-"]
    digit {digit}]. The whole string must be a number in this format.
     The result is the long real number that is the nearest to the value
    written in the string. If two numbers are equally near, it is the one
    with the even last binary digit.
     Sets `Done` to FALSE and returns 0 if `s` is not a number. Sets `Done` to
    FALSE and returns infinity if the value is too large for a long real
    number. Sets `Done` to TRUE otherwise.
%RU Возвращает длинное вещественное число, преобразованное из строки `s`.
     Формат: ["-"] цифра {цифра} ["." {цифра}] [("E" | "e" | "D") ["+" | "-"]
    цифра {цифра}]. Вся строка должна быть числом в этом формате.
     Результат -- длинное вещественное число, ближайшее к значению,
    записанному в строке. Если два числа одинаково близки, берётся то,
    у которого последняя двоичная цифра чётная.
     Присваивает `Done` значение FALSE и возвращает 0, если `s` не является
    числом. Присваивает `Done` значение FALSE и возвращает бесконечность,
    если значение слишком велико для длинного вещественного числа. Иначе
    присваивает `Done` значение TRUE. *)
PROCEDURE LongVal*(IN s: ARRAY OF CHAR): LONGREAL;
VAR neg: BOOLEAN;
  m: HUGEINT;
  e: INTEGER;
  x: LONGREAL;
BEGIN Parse(s, 53, -1022, 1023, neg, m, e);
  IF m >= two52 THEN m := m - two52 + LONG(e + 1023) * two52 END;
  x := SYSTEM.VAL(LONGREAL, m);
  IF neg THEN x := -x END;
  RETURN x
END LongVal;

(** Returns a real number converted from string `s`.
     See `LongVal` for the format and for the meaning of `Done`. The value
    written in the string is rounded once, to the nearest real number.
%RU Возвращает вещественное число, преобразованное из строки `s`.
     Формат и смысл `Done` описаны у `LongVal`. Значение, записанное
    в строке, округляется один раз, до ближайшего вещественного числа. *)
PROCEDURE Val*(IN s: ARRAY OF CHAR): REAL;
CONST two23 = 800000H; (* 2^23 *)
VAR neg: BOOLEAN;
  m: HUGEINT;
  e, i: INTEGER;
  x: REAL;
BEGIN Parse(s, 24, -126, 127, neg, m, e); i := SHORT(m);
  IF i >= two23 THEN i := i - two23 + (e + 127) * two23 END;
  x := SYSTEM.VAL(REAL, i);
  IF neg THEN x := -x END;
  RETURN x
END Val;

(* From a number to a string *)

(* Puts in d the decimal digits of the exact value of x, x > 0.
    The value is 0.d[0]d[1]...d[nd - 1] * 10^point. The first digit and
   the last digit are not '0' *)
PROCEDURE GetDigits(x: LONGREAL; VAR d: Digits; VAR nd, point: INTEGER);
VAR a: Long;
  m: HUGEINT;
  e, i, v, unit: INTEGER;
BEGIN m := SYSTEM.VAL(HUGEINT, x); (* x = m * 2^e *)
  e := SHORT(m DIV two52); m := m MOD two52;
  IF e = 0 THEN e := -1074 ELSE m := m + two52; DEC(e, 1075) END;
  WHILE (e < 0) & ~ODD(m) DO m := m DIV 2; INC(e) END;
  a.d[0] := SHORT(m MOD base); a.d[1] := SHORT(m DIV base);
  IF a.d[1] # 0 THEN a.len := 2 ELSE a.len := 1 END;
  IF e >= 0 THEN point := 0;
    WHILE e >= 29 DO Mul(a, two29); DEC(e, 29) END;
    Mul(a, ASH(1, e))
  ELSE point := e; (* m * 2^e = m * 5^(-e) / 10^(-e) *)
    WHILE e <= -13 DO Mul(a, five13); INC(e, 13) END;
    v := 1; WHILE e < 0 DO v := v * 5; INC(e) END;
    Mul(a, v)
  END;
  nd := 0; i := a.len - 1; v := a.d[i];
  unit := base DIV 10; WHILE unit > v DO unit := unit DIV 10 END;
  REPEAT
    WHILE unit # 0 DO d[nd] := CHR(ORD('0') + v DIV unit MOD 10); INC(nd);
      unit := unit DIV 10
    END;
    DEC(i); IF i >= 0 THEN v := a.d[i]; unit := base DIV 10 END
  UNTIL i < 0;
  INC(point, nd);
  WHILE d[nd - 1] = '0' DO DEC(nd) END
END GetDigits;

(* Rounds the number given by its decimal digits to the first `keep` digits.
   See GetDigits for the meaning of d, nd and point. A half is rounded up.
   nd = 0 means that the number became zero *)
PROCEDURE Round(VAR d: Digits; VAR nd, point: INTEGER; keep: INTEGER);
VAR i: INTEGER;
BEGIN
  IF keep < 0 THEN nd := 0
  ELSIF keep < nd THEN
    IF d[keep] >= '5' THEN i := keep - 1;
      WHILE (i >= 0) & (d[i] = '9') DO DEC(i) END;
      IF i >= 0 THEN d[i] := CHR(ORD(d[i]) + 1); nd := i + 1
      ELSE d[0] := '1'; nd := 1; INC(point)
      END
    ELSE nd := keep;
      WHILE (nd > 0) & (d[nd - 1] = '0') DO DEC(nd) END
    END
  END
END Round;

(* Appends c to the string in s of length i. Sets Done to FALSE if there
   is no room *)
PROCEDURE Put(c: CHAR; VAR s: ARRAY OF CHAR; VAR i: INTEGER);
BEGIN
  IF i < LEN(s) - 1 THEN s[i] := c; INC(i) ELSE Done := FALSE END
END Put;

(* Appends n characters c *)
PROCEDURE PutN(c: CHAR; n: INTEGER; VAR s: ARRAY OF CHAR; VAR i: INTEGER);
BEGIN WHILE (n > 0) & Done DO Put(c, s, i); DEC(n) END
END PutN;

(* Appends digits d[from], ..., d[from + n - 1]. The digits that are not
   in d are '0' *)
PROCEDURE PutDigits(IN d: Digits; nd, from, n: INTEGER;
  VAR s: ARRAY OF CHAR; VAR i: INTEGER);
BEGIN
  WHILE (n > 0) & Done DO
    IF (0 <= from) & (from < nd) THEN Put(d[from], s, i)
    ELSE Put('0', s, i)
    END;
    INC(from); DEC(n)
  END
END PutDigits;

(* If x is not a number or is infinity, puts its name in s in a field of
   n characters and returns TRUE *)
PROCEDURE Special(x: LONGREAL; n: INTEGER; VAR s: ARRAY OF CHAR): BOOLEAN;
VAR m: HUGEINT;
  i: INTEGER;
  special: BOOLEAN;
BEGIN m := SYSTEM.VAL(HUGEINT, x);
  special := m DIV two52 MOD 800H = 7FFH;
  IF special THEN i := 0;
    IF m MOD two52 # 0 THEN PutN(' ', n - 3, s, i);
      Put('N', s, i); Put('a', s, i); Put('N', s, i)
    ELSE
      IF m < 0 THEN PutN(' ', n - 9, s, i); Put('-', s, i)
      ELSE PutN(' ', n - 8, s, i)
      END;
      Put('I', s, i); Put('n', s, i); Put('f', s, i); Put('i', s, i);
      Put('n', s, i); Put('i', s, i); Put('t', s, i); Put('y', s, i)
    END;
    s[i] := 0X
  END;
  RETURN special
END Special;

(* Converts x to string s in an exponential form, see Str and LongStr *)
PROCEDURE Exp(x: LONGREAL; n: INTEGER; long: BOOLEAN; VAR s: ARRAY OF CHAR);
VAR d: Digits;
  nd, point, i, e, sign: INTEGER;
  most: INTEGER; (* The greatest number of digits *)
  least: INTEGER; (* The number of digits if the field is short *)
  expDigits: INTEGER; (* The number of digits of the exponent *)
  room: INTEGER; (* The number of digits that fit in the field *)
BEGIN Done := TRUE;
  IF ~Special(x, n, s) THEN i := 0;
    IF long THEN most := 17; least := 15; expDigits := 3
    ELSE most := 9; least := 6; expDigits := 2
    END;
    IF x < 0 THEN sign := 1; x := -x ELSE sign := 0 END;
    IF n < 0 THEN n := 0 END;
    (* A digit, a point, digits, a letter, a sign, digits of the exponent *)
    room := n - sign - 3 - expDigits;
    IF room > most THEN room := most ELSIF room < 2 THEN room := 2 END;
    IF x = 0 THEN nd := 0; point := 1; sign := 0
    ELSE GetDigits(x, d, nd, point);
      IF room > least THEN Round(d, nd, point, room)
      ELSE Round(d, nd, point, least)
      END
    END;
    IF nd > room THEN room := nd END; (* Zeros at the end are not written *)
    PutN(' ', n - sign - room - 3 - expDigits, s, i);
    IF sign # 0 THEN Put('-', s, i) END;
    PutDigits(d, nd, 0, 1, s, i); Put('.', s, i);
    PutDigits(d, nd, 1, room - 1, s, i);
    IF long THEN Put('D', s, i) ELSE Put('E', s, i) END;
    e := point - 1;
    IF e < 0 THEN Put('-', s, i); e := -e ELSE Put('+', s, i) END;
    IF expDigits = 3 THEN Put(CHR(ORD('0') + e DIV 100), s, i) END;
    Put(CHR(ORD('0') + e DIV 10 MOD 10), s, i);
    Put(CHR(ORD('0') + e MOD 10), s, i);
    s[i] := 0X
  END
END Exp;

(* Converts x to string s in a normal form, see StrFix and LongStrFix *)
PROCEDURE Fix(x: LONGREAL; n, k: INTEGER; VAR s: ARRAY OF CHAR);
VAR d: Digits;
  nd, point, i, sign, pad: INTEGER;
BEGIN Done := TRUE;
  IF ~Special(x, n, s) THEN i := 0;
    IF x < 0 THEN sign := 1; x := -x ELSE sign := 0 END;
    IF n < 0 THEN n := 0 END;
    IF k < 0 THEN k := 0 END;
    IF x = 0 THEN nd := 0
    ELSE GetDigits(x, d, nd, point);
      (* nd - point is the number of digits after the decimal point *)
      IF k < nd - point THEN Round(d, nd, point, point + k) END
    END;
    IF nd = 0 THEN point := 0; sign := 0 END; (* Zero is written without '-' *)
    pad := n - sign;
    IF point > 0 THEN DEC(pad, point) ELSE DEC(pad) END;
    IF k # 0 THEN DEC(pad) END;
    IF pad > k THEN PutN(' ', pad - k, s, i) END;
    IF sign # 0 THEN Put('-', s, i) END;
    IF point > 0 THEN PutDigits(d, nd, 0, point, s, i) ELSE Put('0', s, i) END;
    IF k # 0 THEN Put('.', s, i); PutDigits(d, nd, point, k, s, i) END;
    s[i] := 0X
  END
END Fix;

(** Converts real number `x` to string `s` in an exponential form, like
    1.5E+00.
     `n` is the minimum number of characters (`s` is prepended with spaces).
    It also sets the number of digits: `x` is rounded to as many digits as
    fit in `n` characters, but not more than to 9 digits and not less than
    to 6 digits. Zeros at the end are not written if they do not fit in `n`
    characters, but there is always a digit after the point.
     Infinity is written as Infinity or -Infinity, and what is not a number
    as NaN.
     Sets `Done` to FALSE if the result does not fit in `s`.
%RU Преобразует вещественное число `x` в строку `s` в экспоненциальной
    форме, как 1.5E+00.
     `n` -- минимальное количество литер (`s` дополняется пробелами слева).
    Оно задаёт и количество цифр: `x` округляется до стольких цифр, сколько
    помещается в `n` литер, но не более чем до 9 и не менее чем до 6 цифр.
    Нули в конце не пишутся, если они не помещаются в `n` литер, но после
    точки всегда есть цифра.
     Бесконечность записывается как Infinity или -Infinity, а то, что
    не является числом, как NaN.
     Присваивает `Done` значение FALSE, если результат не помещается в `s`. *)
PROCEDURE Str*(x: REAL; n: INTEGER; VAR s: ARRAY OF CHAR);
BEGIN Exp(x, n, FALSE, s)
END Str;

(** Converts long real number `x` to string `s` in an exponential form, like
    1.5D+000.
     `n` is the minimum number of characters (`s` is prepended with spaces).
    It also sets the number of digits as in `Str`, but `x` is rounded not
    more than to 17 digits and not less than to 15 digits.
%RU Преобразует длинное вещественное число `x` в строку `s`
    в экспоненциальной форме, как 1.5D+000.
     `n` -- минимальное количество литер (`s` дополняется пробелами слева).
    Оно задаёт и количество цифр, как в `Str`, но `x` округляется не более
    чем до 17 и не менее чем до 15 цифр. *)
PROCEDURE LongStr*(x: LONGREAL; n: INTEGER; VAR s: ARRAY OF CHAR);
BEGIN Exp(x, n, TRUE, s)
END LongStr;

(** Converts real number `x` to string `s` in a normal form, like 1.50.
     `n` means the minimum number of characters (`s` is prepended with spaces).
     `k` means the number of digits after a decimal point. If `k` <= 0,
    the number is written without a decimal point.
     The exact value of `x` is rounded to `k` digits after the decimal point,
    and a half is rounded away from zero. If the result is zero, it is
    written without a minus.
     Infinity is written as Infinity or -Infinity, and what is not a number
    as NaN.
     Sets `Done` to FALSE if the result does not fit in `s`.
%RU Преобразует вещественное число `x` в строку `s` в обычной форме,
    как 1.50.
     `n` -- минимальное количество литер (`s` дополняется пробелами слева).
     `k` -- количество цифр после запятой (которая выводится как точка).
    Если `k` <= 0, число записывается без точки.
     Точное значение `x` округляется до `k` цифр после запятой, причём
    половина округляется в сторону от нуля. Если результат равен нулю,
    он записывается без минуса.
     Бесконечность записывается как Infinity или -Infinity, а то, что
    не является числом, как NaN.
     Присваивает `Done` значение FALSE, если результат не помещается в `s`. *)
PROCEDURE StrFix*(x: REAL; n, k: INTEGER; VAR s: ARRAY OF CHAR);
BEGIN Fix(x, n, k, s)
END StrFix;

(** Converts long real number `x` to string `s` in a normal form, see `StrFix`.
%RU Преобразует длинное вещественное число `x` в строку `s` в обычной форме,
    см. `StrFix`. *)
PROCEDURE LongStrFix*(x: LONGREAL; n, k: INTEGER; VAR s: ARRAY OF CHAR);
BEGIN Fix(x, n, k, s)
END LongStrFix;

BEGIN Done := TRUE
END Reals.
