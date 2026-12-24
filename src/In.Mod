MODULE In;
(** Module In provides a set of basic routines for formatted input of
    characters, character sequences, numbers, and names. It assumes a standard
    input stream with a current position that can be reset to the beginning of
    the stream (but may not always do so on Linux/Unix or Windows).

    Module In as in Oakwood Guidlines for  Oberon-2 Compiler Developers, 1995.
     With the following changes:
     LongInt, Int, Int16 read and parse minus signs first.
     Char reads a 2-byte character. On Linux it decodes input as UTF-8.
    On Windows it uses ReadConsoleW WinAPI call if console is attached,
    otherwise ReadFile is used and input is decoded from UTF-8.
     Open may not rewind.
     Extra procedures: Line, HugeInt, Int16.

%RU Модуль In предоставляет набор основных процедур для форматированного ввода
    литер, последовательностей литер, чисел и имён. Он предполагает наличие
    стандартного потока ввода с текущей позицией, которая может быть сброшена
    в начало потока (но не всегда это возможно в Linux/Unix или Windows).
    
    Модуль In как в Oakwood Guidlines for Oberon-2 Compiler Developers, 1995.
     Со следующими изменениями:         
     LongInt, Int, Int16 сначала читают и распознают знаки минус.         
     Char читает 2-байтовую литеру. В Linux он декодирует вводимые данные как
    UTF-8. В Windows используется вызов ReadConsoleW из WinAPI если консоль
    подключена, в противном случае используется ReadFile и ввод автоматически
    декодируется из UTF-8.
     Open не может перематывать.
     Дополнительные процедуры: Line, HugeInt, Int16. *)

IMPORT Platform, SYSTEM, Reals, Out, Utf8;

CONST
  pending = 0; (* readState when at start of input or end of line.
                  Implies nextch undefined. *)
  ready   = 1; (* readState when nextch is defined and contains
                  next character on current line. *)
  eof     = 2; (* readState when at end of file. *)

  (** Codepages, values of cp
%RU   Кодовые страницы, значения cp **)
  singleByte = 1;
  utf8       = 2; (*!TODO also add UTF16 *)

TYPE
  SBYTE = BYTE;
  BYTE* = UBYTE; (** 8-bit unsigned integer, 0..255
%RU                  8-битное беззнаковое целое, 0..255 *)

VAR
  (** TRUE after every Open, FALSE after the first error.
       Done indicates the success of an input operation. If Done is TRUE after
      an input operation, the operation was successful and its result is
      valid. An unsuccessful input operation sets Done to FALSE; it remains
      FALSE until the next call to Open. In particular, Done is set to FALSE
      if an attempt is made to read beyond the end of the input stream.
%RU   TRUE после каждого Open, FALSE после первой ошибки.
       Done выражает успешность операции ввода. Если Done равно TRUE после
      операции ввода, то операция была успешной и её результат считается
      действительным. Неудачная операция ввода устанавливает значение Done в
      FALSE; оно остается FALSE до следующего вызова Open. В частности, Done
      устанавливается в FALSE, если была предпринята попытка чтения за пределы
      конца входного потока. *)
  Done-: BOOLEAN;

  nextch: CHAR; (** Maintains 1 character read ahaead except at end of line *)
  lowSurrogate: CHAR; (** Second half of a UTF-16 pair to be returned by the
                          following ReadChar, 0X if there is none *)
  unread: INTEGER; (** A byte that was read but did not belong to the
                       character being read, -1 if there is none *)
  readState: INTEGER;
  cp: INTEGER; (** Input Code Page *)

(** Initialization
%RU Инициализация **)

(** Open sets the current position to the beginning of the input stream.
    Done indicates if the operation was successful.
     Note that on Windows or Linux/Unix rewind may not be possible. Also on
    these OS Open is not strictly required before any other operation.
%RU Open устанавливает текущую позицию в начало входного потока.
    Done указывает, была ли операция успешной.
     Обратите внимание, что на Windows или Linux/Unix перемотка может быть
    невозможна. Кроме того, на этих ОС нет строгого требования вызывать Open
    перед любой другой операцией. *)
PROCEDURE Open*;
VAR error: Platform.ErrorCode;
BEGIN
  (* Rewind STDIN to beginning of file. *)
  error := Platform.Seek(Platform.StdIn, 0, Platform.SeekSet);
  cp := utf8;
  nextch := 0X; lowSurrogate := 0X; unread := -1;
  readState := pending;
  Done := error = 0
END Open;

(** Input operations
%RU Операции ввода **)

(** The following operations require Done = TRUE and guarantee (Done = TRUE
    and the result is valid) or (Done = FALSE). All operations except Char
    skip leading blanks, tabs or end-of-line characters. *)
PROCEDURE GetByte(): INTEGER;
VAR error: Platform.ErrorCode; x, n: INTEGER;
  m: ARRAY 1 OF SBYTE;
BEGIN
  IF unread >= 0 THEN x := unread; unread := -1; readState := ready
  ELSE
    error := Platform.ReadBuf(Platform.StdIn, m, n); x := m[0] MOD 256;
    IF (error = 0) & (n = 1) THEN readState := ready
    ELSE readState := eof; x := 0
    END
  END;
  RETURN x
END GetByte;

PROCEDURE GetChar(VAR x: CHAR): BOOLEAN;
VAR error: Platform.ErrorCode; n: INTEGER; ok: BOOLEAN;
  m: ARRAY 1 OF CHAR;
BEGIN
  error := Platform.ReadBufW(Platform.StdIn, m, n); x := m[0];
  IF (error = 0) & (n = 1) THEN readState := ready; ok := TRUE
  ELSE readState := eof; x := 0X; ok := FALSE
  END ;
RETURN ok END GetChar;

(** Puts in `x` the byte at the current position
%RU Помещает в `x` байт в текущей позиции *)
PROCEDURE Byte*(VAR x: BYTE);
BEGIN
  IF readState = eof THEN Done := FALSE; x := 0
  ELSE x := SYSTEM.VAL(BYTE, SHORT(SHORT(GetByte())));
    IF readState = eof THEN Done := FALSE END
  END
END Byte;

(* Reads the next character into nextch. Bytes that are not a character in
   UTF-8 give U+FFFD, and the byte that has broken a character off is
   left to be read again, as in Files.ReadChar *)
PROCEDURE ReadChar;
CONST bad = 0FFFDH; (* Stands for bytes that are not a character *)
VAR x: INTEGER; (* Code of the character *)
  n: INTEGER; (* Number of bytes of the character that are not read yet *)
  min: INTEGER; (* The least code that needs so many bytes *)
  b: INTEGER;
  c: CHAR;
BEGIN
  IF lowSurrogate # 0X THEN nextch := lowSurrogate; lowSurrogate := 0X
  ELSIF (unread < 0) & GetChar(c) THEN nextch := c
  ELSE x := GetByte();
    IF readState = ready THEN
      IF (cp = utf8) & (x >= 80H) THEN
        IF (0C2H <= x) & (x < 0E0H) THEN n := 1; x := x MOD 32; min := 80H
        ELSIF (0E0H <= x) & (x < 0F0H) THEN n := 2; x := x MOD 16; min := 800H
        ELSIF (0F0H <= x) & (x < 0F5H) THEN n := 3; x := x MOD 8;
          min := 10000H
        ELSE n := 0; x := bad; min := 0 (* Not the first byte of a character *)
        END;
        WHILE n # 0 DO b := GetByte();
          IF (readState = ready) & (b DIV 64 = 2) THEN
            x := x * 64 + b MOD 64; DEC(n)
          ELSE x := bad; n := 0;
            IF readState = ready THEN unread := b
            ELSE readState := ready (* Not the end yet: U+FFFD is given *)
            END
          END
        END;
        IF (x < min) OR (0D800H <= x) & (x < 0E000H) OR (x > 10FFFFH) THEN
          x := bad
        END;
        IF x >= 10000H THEN DEC(x, 10000H); (* Becomes a UTF-16 pair *)
          lowSurrogate := CHR(0DC00H + x MOD 400H); x := 0D800H + x DIV 400H
        END
      END;
      nextch := CHR(x)
    END
  END
END ReadChar;

PROCEDURE StartRead; (* Ensure either nextch is valid or we are at EOF. *)
BEGIN Out.Flush; IF readState = pending THEN ReadChar END
END StartRead;

PROCEDURE StartAndSkip; (* Like StartRead, but also skip over blanks, CR, LF, tab. *)
BEGIN StartRead;
  WHILE (readState = ready) & (nextch <= ' ') DO ReadChar END
END StartAndSkip;

(** Puts in `ch` the character at the current position. May read 1 to 4 bytes
    if decoding from UTF-8 (on Linux/Unix and on Windows if input
    is redirected). Bytes that are not a character in UTF-8 give U+FFFD.
%RU Помещает в `ch` литеру в текущей позиции. Может считывать от 1 до 4 байт
    при декодировании из UTF-8 (в Linux/Unix и в Windows, если ввод
    перенаправляется). Байты, которые не являются литерой в UTF-8, дают
    U+FFFD. *)
PROCEDURE Char*(VAR ch: CHAR);
BEGIN StartRead;
  IF readState = ready THEN ch := nextch;
    IF ch = 0AX THEN readState := pending ELSE ReadChar END
  ELSE Done := FALSE; ch := 0X
  END
END Char;

(* Reads an integer that has the given number of bits and puts it in h.
   If there is no integer at the current position or it does not fit
   in so many bits, sets Done to FALSE and puts 0 in h *)
PROCEDURE ReadInt(bits: INTEGER; VAR h: LONGINT);
VAR ok, neg, hex: BOOLEAN;
  decOk: BOOLEAN; (* The number fits if it is decimal *)
  min: LONGINT; (* The least number of so many bits *)
  dec: LONGINT; (* The number if it is decimal, with a minus: the least
                   number has no positive counterpart *)
  x: LONGINT; (* The number if it is hexadecimal *)
  n: INTEGER; (* Number of hexadecimal digits without the zeros in front *)
  d: INTEGER;
BEGIN StartAndSkip; ok := FALSE;
  IF readState = ready THEN
    neg := nextch = '-'; IF neg THEN ReadChar END;
    IF (readState = ready) & ('0' <= nextch) & (nextch <= '9') THEN
      min := ASH(MIN(LONGINT), bits - 64);
      hex := FALSE; decOk := TRUE; dec := 0; x := 0; n := 0;
      WHILE (readState = ready) & (('0' <= nextch) & (nextch <= '9') OR
            ('A' <= nextch) & (nextch <= 'F')) DO
        IF nextch <= '9' THEN d := ORD(nextch) - ORD('0');
          IF decOk & (dec >= (min + d + 9) DIV 10) THEN dec := dec * 10 - d
          ELSE decOk := FALSE
          END
        ELSE d := ORD(nextch) - ORD('A') + 10; hex := TRUE
        END;
        IF (n # 0) OR (d # 0) THEN INC(n);
          IF n <= bits DIV 4 THEN
            (* A number with the highest bit set is negative: 0FFFFFFFFH
               of 32 bits is -1. Here -min DIV 16 is that bit before the
               last digit is added *)
            IF (n = bits DIV 4) & (x >= -(min DIV 16)) THEN
              INC(x, min DIV 8)
            END;
            x := x * 16 + d
          END
        END;
        ReadChar
      END;
      IF (readState = ready) & (nextch = 'H') THEN ReadChar;
        ok := n <= bits DIV 4;
        IF neg & (x # min) THEN h := -x ELSE h := x END
      ELSIF ~hex & decOk & (neg OR (dec # min)) THEN ok := TRUE;
        IF neg THEN h := dec ELSE h := -dec END
      END
    END
  END;
  WHILE (readState = ready) & (nextch <= ' ') & (nextch # 0AX) DO ReadChar END;
  IF (readState = ready) & (nextch = 0AX) THEN readState := pending END;
  IF ~ok THEN Done := FALSE; h := 0 END
END ReadInt;

(** Returns 64-bit integer at the current position according to the format:
     IntConst = ["-"] digit ({digit} | {hexDigit} "H").
     A hexadecimal digit is a digit or a capital letter from A to F.
    A hexadecimal number that has the highest bit set is negative:
    0FFFFFFFFFFFFFFFFH is -1.
     If there is no number in this format at the current position, or
    the number does not fit in 64 bits, puts 0 in `h` and sets `Done`
    to FALSE.
%RU Возвращает 64-битное целое число в текущей позиции согласно формату:
     IntConst = ["-"] digit ({digit} | {hexDigit} "H").
     Шестнадцатеричная цифра это цифра или заглавная буква от A до F.
    Шестнадцатеричное число, в котором установлен старший бит,
    отрицательное: 0FFFFFFFFFFFFFFFFH это -1.
     Если в текущей позиции нет числа в этом формате или число
    не помещается в 64 бита, помещает в `h` ноль и присваивает `Done`
    значение FALSE. *)
PROCEDURE HugeInt*(VAR h: LONGINT);
BEGIN ReadInt(64, h)
END HugeInt;

(** Returns 16-bit integer in the same way as HugeInt does. The number
    must fit in 16 bits: from -32768 to 32767, or up to 0FFFFH
%RU Возвращает 16-битное целое число так же, как это делает HugeInt.
    Число должно помещаться в 16 бит: от -32768 до 32767 или до 0FFFFH *)
PROCEDURE Int16*(VAR i: SHORTINT);
VAR h: LONGINT;
BEGIN ReadInt(16, h); i := SHORT(SHORT(h))
END Int16;

(** Returns 32-bit integer in the same way as HugeInt does. The number
    must fit in 32 bits: from -2147483648 to 2147483647, or up to
    0FFFFFFFFH
%RU Возвращает 32-битное целое число так же, как это делает HugeInt.
    Число должно помещаться в 32 бита: от -2147483648 до 2147483647
    или до 0FFFFFFFFH *)
PROCEDURE Int*(VAR i: INTEGER); (*32-bit INTEGER alias*)
VAR h: LONGINT;
BEGIN ReadInt(32, h); i := SHORT(h)
END Int;

(** Alias for Int. Does the same thing
%RU Псевдоним для Int. Делает то же самое *)
PROCEDURE LongInt*(VAR i: INTEGER);
BEGIN Int(i)
END LongInt;

(** Reads a line of characters until CR, LF or end of file
%RU Считывает строку литер до первого CR, LF или конца файла *)
PROCEDURE Line*(VAR line: ARRAY OF CHAR);
VAR i: INTEGER;
BEGIN StartRead; i := 0;
  IF readState # ready THEN Done := FALSE END;
  WHILE (readState = ready) & (nextch # 0DX) & (nextch # 0AX) DO
    IF i < LEN(line) - 1 THEN line[i] := nextch; INC(i) ELSE Done := FALSE END;
    ReadChar
  END;
  line[i] := 0X;
  IF (readState = ready) & (nextch = 0DX) THEN ReadChar END;
  IF (readState = ready) & (nextch = 0AX) THEN readState := pending END
END Line;

(** Reads a word and put it in `s`.
     Skips whitespaces, reads characters until the next whitespace
    and puts the read word in `s`, then skips whitespaces until the next
    non-whitespace or a new line character. Skips the new line character
%RU Читает слово и помещает его в `s`.
     Пропускает пробельные литеры, считывает литеры до следующей пробельной
    литеры и помещает прочитанное слово в `s`, затем пропускает литеры до
    следующей непробельной литеры или литеры новой строки.
    Пропускает символ новой строки *)
PROCEDURE Word*(VAR s: ARRAY OF CHAR);
VAR i: INTEGER;
BEGIN StartAndSkip; i := 0;
  IF readState # ready THEN Done := FALSE END;
  WHILE (readState = ready) & (nextch > ' ') DO
    IF i < LEN(s) - 1 THEN s[i] := nextch; INC(i) ELSE Done := FALSE END;
    ReadChar
  END;
  s[i] := 0X;
  WHILE (readState = ready) & (nextch <= ' ') & (nextch # 0AX) DO ReadChar END;
  IF (readState = ready) & (nextch = 0AX) THEN readState := pending END
END Word;

(** Reads a string literal and puts it in `s`.
     A string literal is a quoted sequence of characters that may include
    spaces but not other whitespaces (tabs, new lines etc.). The quotes can
    be single or double quotes. The string must begin and end with the same
    quotation marks.
     If there is no string literal at the current position or it has no
    closing quotation mark, sets `Done` to FALSE.
     Then skips whitespaces until the next non-whitespace or a new line
    character. Skips the new line character
%RU Считывает строковый литерал и помещает его в `s`.
     Строковый литерал -- это заключенная в кавычки последовательность литер,
    которая может включать в себя пробелы, но не другие пробельные литеры
    (табуляции, новые строки и т. п.). Кавычки могут быть одинарные или
    двойные. Строка должна начинаться и заканчиваться одинаковыми кавычками.
     Если в текущей позиции нет строкового литерала или у него нет
    закрывающей кавычки, присваивает `Done` значение FALSE.
     Затем пропускает литеры до следующей непробельной литеры или литеры
    новой строки. Пропускает символ новой строки *)
PROCEDURE String*(VAR s: ARRAY OF CHAR);
VAR i: INTEGER;
  q: CHAR; (* ' or " *)
BEGIN StartAndSkip; i := 0;
  IF (readState = ready) & ((nextch = '"') OR (nextch = "'")) THEN
    q := nextch; ReadChar;
    WHILE (readState = ready) & (nextch >= ' ') & (nextch # q) DO
      IF i < LEN(s) - 1 THEN s[i] := nextch; INC(i) ELSE Done := FALSE END;
      ReadChar
    END;
    IF (readState = ready) & (nextch = q) THEN ReadChar
    ELSE Done := FALSE
    END
  ELSE Done := FALSE
  END;
  s[i] := 0X;
  WHILE (readState = ready) & (nextch <= ' ') & (nextch # 0AX) DO ReadChar END;
  IF (readState = ready) & (nextch = 0AX) THEN readState := pending END
END String;

(** Reads the name `s` at the current position according to the file name
    format of the operating system (e.g. "lib/My.Mod" under Unix).
     The name is read in the same way as a word is read by `Word`, so
    it cannot have spaces in it.
%RU Считывает имя `s` в текущей позиции в соответствии с форматом имени файла
    операционной системы (например, "lib/My.Mod" под Unix).
     Имя считывается так же, как `Word` считывает слово, поэтому в нём
    не может быть пробелов. *)
PROCEDURE Name*(VAR s: ARRAY OF CHAR);
BEGIN Word(s)
END Name;

(** Reads and puts in `x` a 32-bit real number (REAL) in format:
     ["-"] digit {digit} ["." {digit}] [("E" | "e" | "D") ["+" | "-"]
    digit {digit}].
     The number is a sequence of characters up to a space or the end of
    the line. If it is not in this format or is too large, sets `Done` to
    FALSE, see `Reals.LongVal`.
%RU Считывает и помещает в `x` 32-битное вещественное число (REAL)
    согласно формату:
     ["-"] цифра {цифра} ["." {цифра}] [("E" | "e" | "D") ["+" | "-"]
    цифра {цифра}].
     Число -- это последовательность литер до пробела или конца строки.
    Если она не соответствует формату или число слишком велико, присваивает
    `Done` значение FALSE, см. `Reals.LongVal`. *)
PROCEDURE Real*(VAR x: SHORTREAL);
VAR s: ARRAY 1024 OF CHAR;
BEGIN StartAndSkip; Word(s);
  x := Reals.Val(s);
  IF ~Reals.Done THEN Done := FALSE END
END Real;

(** Reads and puts in `x` a 64-bit real number (LONGREAL) in the same
    format as `Real`.
%RU Считывает и помещает в `x` 64-битное вещественное число (LONGREAL)
    в том же формате, что и `Real`. *)
PROCEDURE LongReal*(VAR x: REAL);
VAR s: ARRAY 1024 OF CHAR;
BEGIN StartAndSkip; Word(s);
  x := Reals.LongVal(s);
  IF ~Reals.Done THEN Done := FALSE END
END LongReal;

BEGIN
  cp := utf8;
  nextch := 0X; lowSurrogate := 0X; unread := -1;
  readState := pending;
  Done := TRUE
END In.
