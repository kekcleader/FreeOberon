MODULE Int;
(** Module for conversion of integers to and from a string
%RU Модуль для преобразования целых чисел в строку и из строки *)
IMPORT Strings;

(** Converts integer `n` to string `s`.
     If the size of s is not large enough to hold the number, the number is
    cut at its end, the same way as strings are cut in module Strings.
%RU Преобразует целое число `n` в строку `s`.
     Если длина s недостаточна, чтобы вместить число, оно усекается с конца,
    так же, как усекаются строки в модуле Strings. *)
PROCEDURE Str*(n: INTEGER; VAR s: ARRAY OF CHAR);
VAR q: ARRAY 12 OF CHAR; (* Holds the longest number, -2147483648 *)
  i, j: INTEGER;
  neg: BOOLEAN;
BEGIN
  IF n = MIN(INTEGER) THEN q := '-2147483648'; i := 0 (* -n does not exist *)
  ELSE neg := n < 0; n := ABS(n); i := LEN(q) - 1; q[i] := 0X;
    REPEAT DEC(i); q[i] := CHR(ORD('0') + n MOD 10); n := n DIV 10
    UNTIL n = 0;
    IF neg THEN DEC(i); q[i] := '-' END
  END;
  j := 0;
  WHILE (q[i] # 0X) & (j < LEN(s) - 1) DO s[j] := q[i]; INC(i); INC(j) END;
  s[j] := 0X
END Str;

(** Returns the contents of string `s` converted to an integer. Sets `ok` to
    TRUE if `s` contains a valid representation of an integer number,
    otherwise sets `ok` to FALSE and returns 0.
     A valid representation consists of decimal digits, before which there
    may be a minus sign. The number must be in the range of type INTEGER.
%RU Возвращает содержимое строки `s` в виде целого числа. Устанавливает `ok` в
    TRUE, если `s` содержит правильное представление целого числа, в противном
    случае устанавливает `ok` в FALSE и возвращает 0.
     Правильное представление состоит из десятичных цифр, перед которыми
    может стоять знак минус. Число должно быть в диапазоне типа INTEGER. *)
PROCEDURE ValEx*(IN s: ARRAY OF CHAR; VAR ok: BOOLEAN): INTEGER;
CONST least = -214748364; (* The least integer without its last digit, 8 *)
VAR i, n, digit: INTEGER;
  neg, fits: BOOLEAN;
BEGIN n := 0; ok := FALSE; fits := TRUE;
  IF s[0] = '-' THEN neg := TRUE; i := 1 ELSE neg := FALSE; i := 0 END;
  (* The number is collected as a negative one, because the least integer
     has no positive counterpart *)
  WHILE ('0' <= s[i]) & (s[i] <= '9') DO ok := TRUE;
    digit := ORD(s[i]) - ORD('0');
    IF (n < least) OR (n = least) & (digit > 8) THEN fits := FALSE
    ELSE n := n * 10 - digit
    END;
    INC(i)
  END;
  IF ~neg & (n = MIN(INTEGER)) THEN fits := FALSE END;
  IF ~ok OR ~fits OR (s[i] # 0X) THEN ok := FALSE; n := 0
  ELSIF ~neg THEN n := -n
  END ;
RETURN n END ValEx;

(** Returns the contents of string `s` converted to an integer. If `s`
    does not contain a valid representation of an integer number, returns 0
%RU Возвращает содержимое строки `s`, преобразованное в целое число. Если `s`
    не содержит правильного представления целого числа, возвращается 0 *)
PROCEDURE Val*(IN s: ARRAY OF CHAR): INTEGER;
VAR ok: BOOLEAN;
BEGIN RETURN ValEx(s, ok) END Val;

(** Inserts a textual representation of integer `n` in position `pos` of
    string `s`
%RU Вставляет текстовое представление целого числа `n` в позицию `pos`
    строки `s` *)
PROCEDURE Insert*(n: INTEGER; pos: INTEGER; VAR s: ARRAY OF CHAR);
VAR sn: ARRAY 30 OF CHAR;
BEGIN Str(n, sn); Strings.Insert(sn, pos, s)
END Insert;

(** Appends a textual representation of integer `n` to the end of string `s`
%RU Добавляет текстовое представление целого числа `n` в конец строки `s` *)
PROCEDURE Append*(n: INTEGER; VAR s: ARRAY OF CHAR);
VAR sn: ARRAY 30 OF CHAR;
BEGIN Str(n, sn); Strings.Append(sn, s)
END Append;

END Int.
