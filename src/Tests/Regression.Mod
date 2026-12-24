MODULE Regression;
(** Checks for defects that were fixed in modules Files, Int, Random, Strings
    and Utf8.
    Prints every failed check. Exit code is 1 if there were any.
     Usage: fob Regression.Mod, then run the program *)
IMPORT Args, Dir, Files, Int, Out, Platform, Random, Reals, Strings, StrList,
  SYSTEM, Texts, Utf8;

TYPE SHORTCHAR = Utf8.SHORTCHAR;

VAR failed: INTEGER;

PROCEDURE Check(ok: BOOLEAN; name: ARRAY OF CHAR);
BEGIN
  IF ~ok THEN INC(failed);
    Out.String('FAILED: '); Out.String(name); Out.Ln
  END
END Check;

PROCEDURE CheckLInt(x: SYSTEM.INT64);
VAR F: Files.File;
  r: Files.Rider;
  y: SYSTEM.INT64;
  b: BYTE;
BEGIN
  F := Files.New(''); Files.Set(r, F, 0);
  Files.WriteLInt(r, x);
  Files.Set(r, F, 0); Files.ReadLInt(r, y);
  Check(x = y, 'Files.WriteLInt, Files.ReadLInt');
  Files.Set(r, F, 0); Files.Read(r, b);
  Check(b = x MOD 100H, 'Files.WriteLInt: least significant byte first');
  Check(Files.Length(F) = 8, 'Files.WriteLInt: length')
END CheckLInt;

(** A file that is deleted while it is opened can still be read *)
PROCEDURE TestDeletedFile;
CONST name = 'Regression.tmp';
VAR F: Files.File;
  r: Files.Rider;
  b: BYTE;
  i, res: INTEGER;
BEGIN
  F := Files.New(name); Files.Set(r, F, 0);
  FOR i := 1 TO 50000 DO Files.Write(r, 7) END; (* More than is buffered *)
  Files.Register(F);
  res := -1; Files.Delete(name, res);
  Check(res = 0, 'Files.Delete: file that is opened');
  Check(Files.Old(name) = NIL, 'Files.Delete: no file with this name');
  Files.Set(r, F, 0); Files.Read(r, b);
  Check((b = 7) & ~r.eof, 'Files.Read: file that is deleted')
END TestDeletedFile;

(** A file that is opened in the program can be renamed, also into a name
    of another opened file *)
PROCEDURE TestRenamedFile;
CONST name = 'Regression.tmp';
  name2 = 'Regression2.tmp';
VAR F, G: Files.File;
  r: Files.Rider;
  res: INTEGER;
BEGIN
  F := Files.New(name); Files.Set(r, F, 0); Files.Write(r, 1);
  Files.Register(F);
  G := Files.New(name2); Files.Set(r, G, 0); Files.Write(r, 2);
  Files.Write(r, 2); Files.Register(G);
  res := -1; Files.Rename(name, name2, res);
  Check(res = 0, 'Files.Rename: file that is opened');
  Check(Files.Old(name) = NIL, 'Files.Rename: no file with the old name');
  F := Files.Old(name2);
  Check((F # NIL) & (Files.Length(F) = 1), 'Files.Rename: the new name');
  Files.Delete(name2, res)
END TestRenamedFile;

PROCEDURE TestFileStrings;
VAR F: Files.File;
  r: Files.Rider;
  s: ARRAY 8 OF CHAR;
  short: ARRAY 2 OF CHAR;
BEGIN
  F := Files.New(''); Files.Set(r, F, 0);
  Files.WriteString(r, 'ab'); Files.WriteString(r, 'cd');
  Check(Files.Length(F) = 6, 'Files.WriteString: 0X after the string');
  Files.Set(r, F, 0); Files.ReadString(r, s);
  Check(s = 'ab', 'Files.ReadString: what WriteString has written');
  Files.Set(r, F, 0); Files.ReadString(r, short); Files.ReadString(r, s);
  Check((short = 'a') & (s = 'cd'), 'Files.ReadString: short array')
END TestFileStrings;

(** A character above U+FFFF is four bytes in a file and two values of
    type CHAR in the program *)
PROCEDURE TestFileChars;
VAR F: Files.File;
  r: Files.Rider;
  b: BYTE;
  c, d: CHAR;
  n: INTEGER;
  ok: BOOLEAN;
BEGIN
  F := Files.New(''); Files.Set(r, F, 0);
  (* U+1F600 *)
  Files.WriteChar(r, CHR(0D83DH)); Files.WriteChar(r, CHR(0DE00H));
  Files.Set(r, F, 0); Files.Read(r, b);
  Check((Files.Length(F) = 4) & (b = 0F0H), 'Files.WriteChar: above U+FFFF');
  F := Files.New(''); Files.Set(r, F, 0);
  Files.Write(r, 0F0H); Files.Write(r, 9FH); Files.Write(r, 98H);
  Files.Write(r, 80H);
  Files.Set(r, F, 0); Files.ReadChar(r, c); Files.ReadChar(r, d);
  Check((ORD(c) = 0D83DH) & (ORD(d) = 0DE00H), 'Files.ReadChar: above U+FFFF');
  (* Bytes that are not UTF-8: a, 80H, b, 0C3H, c, then 0E2H 82H at the end *)
  F := Files.New(''); Files.Set(r, F, 0);
  Files.Write(r, ORD('a')); Files.Write(r, 80H); Files.Write(r, ORD('b'));
  Files.Write(r, 0C3H); Files.Write(r, ORD('c')); Files.Write(r, 0E2H);
  Files.Write(r, 82H);
  Files.Set(r, F, 0); n := 0; ok := TRUE; Files.ReadChar(r, c);
  WHILE ~r.eof & (n < 9) DO
    IF n = 0 THEN ok := ok & (c = 'a')
    ELSIF n = 2 THEN ok := ok & (c = 'b')
    ELSIF n = 4 THEN ok := ok & (c = 'c')
    ELSE ok := ok & (ORD(c) = 0FFFDH)
    END;
    INC(n); Files.ReadChar(r, c)
  END;
  Check(ok & (n = 6), 'Files.ReadChar: bytes that are not UTF-8')
END TestFileChars;

PROCEDURE TestFileLines;
VAR F: Files.File;
  r: Files.Rider;
  s: ARRAY 8 OF SHORTCHAR;
  n: INTEGER;
  ok: BOOLEAN;
BEGIN (* Lines "ab", "", "c", "d" with different line breaks *)
  F := Files.New(''); Files.Set(r, F, 0);
  Files.Write(r, ORD('a')); Files.Write(r, ORD('b')); Files.Write(r, 0DH);
  Files.Write(r, 0AH); Files.Write(r, 0AH); Files.Write(r, ORD('c'));
  Files.Write(r, 0DH); Files.Write(r, ORD('d'));
  Files.Set(r, F, 0); n := 0; ok := TRUE; Files.ReadLine(r, s);
  WHILE ~r.eof & (n < 9) DO INC(n);
    IF n = 1 THEN ok := ok & (s = 'ab')
    ELSIF n = 2 THEN ok := ok & (s = '')
    ELSIF n = 3 THEN ok := ok & (s = 'c')
    ELSE ok := ok & (s = 'd')
    END;
    Files.ReadLine(r, s)
  END;
  Check(ok, 'Files.ReadLine: lines'); Check(n = 4, 'Files.ReadLine: count')
END TestFileLines;

(** On Linux and macOS Args.Get read memory outside of the list of arguments
    when the number was negative. On Windows the result was right before *)
PROCEDURE TestArgs;
VAR s: ARRAY 64 OF CHAR;
BEGIN
  s := 'x'; Args.Get(-1, s);
  Check(s = '', 'Args.Get: negative number');
  s := 'x'; Args.Get(Args.Count() + 1, s);
  Check(s = '', 'Args.Get: number after the last argument')
END TestArgs;

(** Dir.Rewind after Dir.First that failed must not list another folder *)
PROCEDURE TestDir;
VAR d: Dir.Rec;
BEGIN
  Dir.First(d, 'Regression no such folder');
  Check(d.eod & (d.res # 0), 'Dir.First: no such folder');
  Dir.Rewind(d);
  Check(d.eod & (d.res # 0), 'Dir.Rewind: after Dir.First that failed');
  Dir.Close(d);
  Dir.First(d, '.'); Dir.Close(d); Dir.Rewind(d);
  Check(~d.eod & (d.res = 0), 'Dir.Rewind: after Dir.Close');
  Dir.Close(d)
END TestDir;

(* A name that is too long for Files is the name of no file *)
PROCEDURE TestLongFileName;
VAR s: ARRAY 3000 OF CHAR;
  i, res: INTEGER;
BEGIN
  FOR i := 0 TO 2998 DO s[i] := 'a' END;
  s[2999] := 0X; Check(Files.Old(s) = NIL, 'Files.Old, name of 2999');
  Files.Delete(s, res); Check(res # 0, 'Files.Delete, name of 2999');
  s[1] := '/'; Check(Files.Old(s) = NIL, 'Files.Old, path of 2999');
  Files.Delete(s, res); Check(res # 0, 'Files.Delete, path of 2999');
  s[300] := 0X; Check(Files.Old(s) = NIL, 'Files.Old, path of 300');
  s[1] := 'a'; Check(Files.Old(s) = NIL, 'Files.Old, name of 300');
  s[254] := 0X; Check(Files.Old(s) = NIL, 'Files.Old, name of 254')
END TestLongFileName;

(* After a byte is read, eof is FALSE, whatever it was before *)
PROCEDURE TestFileEof;
VAR F: Files.File;
  r, w: Files.Rider;
  b: BYTE;
BEGIN F := Files.New(''); Files.Set(r, F, 0); Files.Set(w, F, 0);
  Files.Read(r, b); Check(r.eof, 'Files.Read: eof in an empty file');
  Files.Write(w, 65); Files.Read(r, b);
  Check((b = 65) & ~r.eof, 'Files.Read: eof after the file has grown')
END TestFileEof;

(* A file that is longer than one buffer of Files is truncated *)
PROCEDURE TestFileTruncate;
VAR F: Files.File;
  r, w: Files.Rider;
  i: INTEGER;
  b: BYTE;
  ok: BOOLEAN;
BEGIN F := Files.New(''); Files.Set(w, F, 0);
  FOR i := 0 TO 9999 DO b := i MOD 251; Files.Write(w, b) END;
  Files.Truncate(F, 100);
  Check(Files.Length(F) = 100, 'Files.Truncate: length');
  (* The rider is after the new end, so it continues from the end *)
  FOR i := 100 TO 5999 DO b := i MOD 241; Files.Write(w, b) END;
  Check(Files.Length(F) = 6000, 'Files.Truncate: length after writing');
  Files.Set(r, F, 0); ok := TRUE;
  FOR i := 0 TO 5999 DO Files.Read(r, b);
    IF i < 100 THEN ok := ok & (b = i MOD 251)
    ELSE ok := ok & (b = i MOD 241)
    END
  END;
  Check(ok, 'Files.Truncate: bytes after writing');
  Files.Truncate(F, 7000);
  Check(Files.Length(F) = 6000, 'Files.Truncate: position after the end')
END TestFileTruncate;

(* A file that is longer than all buffers of Files, so that it is written
   as a temporary file first, is registered, opened by its name and
   replaced by another file with this name. It matters when temporary
   files are on another volume than the file *)
PROCEDURE TestFileRegisterLarge;
CONST name = 'Regression.tmp';
VAR F, G, H: Files.File;
  r: Files.Rider;
  i, res: INTEGER;
  b: BYTE;
BEGIN F := Files.New(name); Files.Set(r, F, 0);
  FOR i := 1 TO 20000 DO Files.Write(r, 65) END;
  Files.Register(F); G := Files.Old(name);
  Check(G = F, 'Files.Old: large file that is registered');
  H := Files.New(name); Files.Set(r, H, 0); Files.Write(r, 66);
  Files.Register(H);
  Files.Set(r, F, 19999); Files.Read(r, b);
  Check((Files.Length(F) = 20000) & (b = 65),
    'Files.Register: large file that had this name');
  G := Files.Old(name);
  Check(G = H, 'Files.Old: file registered in place of a large one');
  Files.Delete(name, res)
END TestFileRegisterLarge;

PROCEDURE TestFiles;
VAR x: SYSTEM.INT64;
  i: INTEGER;
BEGIN x := 1;
  FOR i := 0 TO 62 DO
    CheckLInt(x); CheckLInt(-x); CheckLInt(x - 1);
    IF i < 62 THEN x := x * 2 END
  END;
  TestDeletedFile; TestRenamedFile; TestFileStrings; TestFileChars;
  TestFileLines; TestLongFileName; TestFileEof; TestFileTruncate;
  TestFileRegisterLarge
END TestFiles;

PROCEDURE TestInt;
VAR s: ARRAY 12 OF CHAR;
  short: ARRAY 4 OF CHAR;
  n: INTEGER;
  ok: BOOLEAN;
BEGIN
  Int.Str(-2147483647 - 1, s);
  Check(s = '-2147483648', 'Int.Str: least integer');
  Int.Str(1234, short); Check(short = '123', 'Int.Str: number does not fit');
  ok := TRUE; n := Int.ValEx('4294967297', ok);
  Check(~ok & (n = 0), 'Int.ValEx: number is too large')
END TestInt;

(* An empty string terminated the program if the strings before it had
   filled the buffer of Out, which has 128 characters, to the end.
   This was so until Out.String began to put characters one by one *)
PROCEDURE TestOut;
VAR s: ARRAY 65 OF CHAR;
  i: INTEGER;
BEGIN
  FOR i := 0 TO 63 DO s[i] := ' ' END;
  s[64] := 0X; Out.String(s); Out.String(s); Out.String(''); Out.Ln
END TestOut;

PROCEDURE TestRandom;
BEGIN
  Random.PutSeed(739806647); (* The next seed is the greatest one, 2^31 - 2 *)
  Check(Random.Uniform() < 1.0, 'Random.Uniform < 1')
END TestRandom;

PROCEDURE TestReals;
VAR s: ARRAY 64 OF CHAR;
  x: Reals.LONGREAL;
BEGIN
  Reals.StrFix(1.0E10, 0, 2, s);
  Check(s = '10000000000.00', 'Reals.StrFix: number above 1E9');
  Reals.StrFix(0.09, 0, 1, s);
  Check(s = '0.1', 'Reals.StrFix: 0.09 with one digit');
  Reals.StrFix(0.5, 0, 0, s);
  Check(s = '1', 'Reals.StrFix: half is rounded away from zero');
  Reals.StrFix(-0.001, 0, 2, s);
  Check(s = '0.00', 'Reals.StrFix: zero without a minus');
  x := Reals.LongVal('0.3'); Reals.LongStr(x, 23, s);
  Check(s = '2.9999999999999999D-001', 'Reals.LongVal: the nearest number');
  x := Reals.LongVal('1E5'); Check(Reals.Done, 'Reals.LongVal: no point');
  Reals.LongStrFix(x, 0, 0, s); Check(s = '100000', 'Reals.LongVal: 1E5');
  x := Reals.LongVal('abc'); Check(~Reals.Done, 'Reals.LongVal: not a number');
  Reals.LongStrFix(x, 0, 0, s); Check(s = '0', 'Reals.LongVal: 0 on failure');
  x := Reals.LongVal('1.5 '); Check(~Reals.Done, 'Reals.LongVal: space')
END TestReals;

PROCEDURE CompareStrings(a, b: ARRAY OF CHAR): INTEGER;
VAR res: INTEGER;
BEGIN
  IF a < b THEN res := -1 ELSIF a > b THEN res := 1 ELSE res := 0 END
RETURN res END CompareStrings;

PROCEDURE TestStrList;
VAR L: StrList.List;
  s: ARRAY 300 OF CHAR;
  all: ARRAY 16 OF CHAR;
  i: INTEGER;
BEGIN L := StrList.New();
  StrList.Append(L, 'b'); StrList.Append(L, 'c'); StrList.Append(L, 'a');
  StrList.Sort(L, CompareStrings);
  StrList.Append(L, 'd'); (* Terminated the program after Sort *)
  all := ''; StrList.First(L, s);
  WHILE ~L.eol DO Strings.Append(s, all); StrList.Next(L, s) END;
  Check(all = 'abcd', 'StrList.Append: after StrList.Sort');
  FOR i := 0 TO 298 DO s[i] := 'x' END;
  s[299] := 0X;
  StrList.Clear(L);
  StrList.Append(L, s); (* Terminated the program *)
  StrList.First(L, s);
  Check(Strings.Length(s) = 255, 'StrList.Append: long string')
END TestStrList;

(* A pattern with many stars that does not match took years *)
PROCEDURE TestStringsMatch;
VAR s: ARRAY 128 OF CHAR;
  p: ARRAY 64 OF CHAR;
  i: INTEGER;
BEGIN
  FOR i := 0 TO 99 DO s[i] := 'a' END;
  s[100] := 0X; p[0] := 'b';
  FOR i := 0 TO 19 DO p[2 * i + 1] := '*'; p[2 * i + 2] := 'a' END;
  p[41] := 0X;
  Check(~Strings.Match(s, p), 'Strings.Match: many stars, no match');
  p[0] := 'a';
  Check(Strings.Match(s, p), 'Strings.Match: many stars');
  Check(Strings.Match('abcabd', '*ab*d') & ~Strings.Match('abcabd', '*ab*c')
    & Strings.Match('', '**') & ~Strings.Match('a', ''),
    'Strings.Match: short strings')
END TestStringsMatch;

PROCEDURE TestStrings;
VAR s: ARRAY 6 OF CHAR;
  t: ARRAY 10 OF CHAR;
BEGIN TestStringsMatch;
  s := 'abcde'; Strings.Insert('XY', 1, s);
  Check((s[5] = 0X) & (s = 'aXYbc'), 'Strings.Insert: tail does not fit');
  t := 'abcdefgh'; Strings.Replace('XY', 3, t);
  Check(t = 'abcXYfgh', 'Strings.Replace: in the middle');
  Strings.Extract('abcdefgh', 1, 5, s);
  Check(s = 'bcdef', 'Strings.Extract: result fills the array');
  s := 'old'; Strings.Extract('abcdefgh', -1, 2, s);
  Check(s = 'ab', 'Strings.Extract: negative position');
  Check(Strings.Pos('bc', 'abc', -1) = 1, 'Strings.Pos: negative position');
  s := 'abcde'; Strings.Delete(s, 1, 7FFFFFFFH); (* Terminated the program *)
  Check(s = 'a', 'Strings.Delete: the greatest count');
  s := 'abcde'; Strings.Delete(s, 2, -1);
  Check(s = 'abcde', 'Strings.Delete: negative count');
  Check((Strings.Pos('', 'abc', 0) = 0) & (Strings.Pos('', 'abc', 2) = 2) &
    (Strings.Pos('', 'abc', 3) = 3) & (Strings.Pos('', 'abc', 4) = -1) &
    (Strings.Pos('', '', 0) = 0), 'Strings.Pos: empty pattern')
END TestStrings;

(** Every character must survive encoding and decoding, in arrays without
    any spare space *)
(* TRUE if text `T` is the characters of `want` *)
PROCEDURE TextIs(T: Texts.Text; want: ARRAY OF CHAR): BOOLEAN;
VAR R: Texts.Reader;
  ch: CHAR;
  i: INTEGER;
  ok: BOOLEAN;
BEGIN Texts.OpenReader(R, T, 0); i := 0; ok := TRUE; Texts.Read(R, ch);
  WHILE ok & ~R.eot DO ok := (want[i] # 0X) & (ch = want[i]);
    INC(i); Texts.Read(R, ch)
  END
RETURN ok & (want[i] = 0X) & (ch = 0X) END TextIs;

(* Reading goes on after the end of a text *)
PROCEDURE TestTextsEnd;
VAR T: Texts.Text;
  W: Texts.Writer;
  R: Texts.Reader;
  ch: CHAR;
  i: INTEGER;
BEGIN NEW(T); Texts.Open(T, ''); Texts.OpenWriter(W);
  Texts.WriteString(W, '12 34'); Texts.Append(T, W.buf);
  Texts.OpenReader(R, T, 4); Texts.Read(R, ch); Texts.Read(R, ch);
  Check(R.eot & (ch = 0X), 'Texts.Read: end of the text');
  FOR i := 1 TO 3 DO Texts.Read(R, ch) END;
  Check(R.eot & (ch = 0X) & (Texts.Pos(R) = 6),
    'Texts.Read: after the end of the text')
END TestTextsEnd;

(* Empty ranges of a text and an empty piece in it *)
PROCEDURE TestTextsEmpty;
VAR T: Texts.Text;
  W: Texts.Writer;
  B: Texts.Buffer;
  s: ARRAY 8 OF CHAR;
  col: INTEGER;
BEGIN NEW(T); Texts.Open(T, ''); Texts.OpenWriter(W);
  NEW(B); Texts.OpenBuf(B);
  Texts.WriteString(W, 'abcd'); Texts.Append(T, W.buf);
  Texts.Save(T, 2, 2, B); Texts.Insert(T, 1, B);
  Check(TextIs(T, 'abcd'), 'Texts.Save: empty range');
  Texts.Save(T, 0, 2, B); Texts.Delete(T, 3, 3, B);
  Check(B.len = 0, 'Texts.Delete: empty range, the buffer');
  Texts.Insert(T, 1, B);
  Check(TextIs(T, 'abcd') & (T.len = 4), 'Texts.Delete: empty range');
  Texts.ChangeColor(T, 1, 1, 5); Texts.GetColor(T, 0, col);
  Check(col = 0, 'Texts.ChangeColor: empty range');
  (* The first half of a UTF-16 pair makes an empty piece *)
  Texts.Write(W, 0D83DX); Texts.Insert(T, 2, W.buf);
  Texts.Write(W, 0DE00X); Texts.Append(T, W.buf);
  s := 'abcd'; s[4] := 0D83DX; s[5] := 0DE00X; s[6] := 0X;
  Check(TextIs(T, s), 'Texts.Read: empty piece in a text')
END TestTextsEmpty;

(* A part of a text is put in the buffer of a writer, and the writer then
   writes more *)
PROCEDURE TestTextsWriterBuffer;
VAR T: Texts.Text;
  W: Texts.Writer;
BEGIN NEW(T); Texts.Open(T, ''); Texts.OpenWriter(W);
  Texts.WriteString(W, 'abcd'); Texts.Append(T, W.buf);
  Texts.Save(T, 0, 2, W.buf); Texts.Write(W, 'x'); Texts.Append(T, W.buf);
  Check(TextIs(T, 'abcdabx'), 'Texts.Write: after Texts.Save to its buffer');
  Texts.Delete(T, 1, 3, W.buf); Texts.Write(W, 'y'); Texts.Append(T, W.buf);
  Check(TextIs(T, 'adabxbcy'),
    'Texts.Write: after Texts.Delete to its buffer')
END TestTextsWriterBuffer;

(* Positions before the beginning of a text and after its end *)
PROCEDURE TestTextsOutside;
VAR T: Texts.Text;
  W: Texts.Writer;
  B: Texts.Buffer;
  R: Texts.Reader;
  ch: CHAR;
BEGIN NEW(T); Texts.Open(T, ''); Texts.OpenWriter(W);
  NEW(B); Texts.OpenBuf(B);
  Texts.WriteString(W, 'abcd'); Texts.Append(T, W.buf);
  Texts.Write(W, 'x'); Texts.Insert(T, 100, W.buf);
  Texts.Write(W, 'y'); Texts.Insert(T, -100, W.buf);
  Check(TextIs(T, 'yabcdx'), 'Texts.Insert: position outside the text');
  Texts.OpenReader(R, T, 100); Texts.Read(R, ch);
  Check(R.eot & (Texts.Pos(R) = 7), 'Texts.OpenReader: after the end');
  Texts.OpenReader(R, T, -100); Texts.Read(R, ch);
  Check((ch = 'y') & (Texts.Pos(R) = 1),
    'Texts.OpenReader: before the beginning');
  Texts.Save(T, -100, 2, B);
  Check(B.len = 2, 'Texts.Save: from before the beginning');
  Texts.Save(T, 100, 200, B);
  Check(B.len = 2, 'Texts.Save: after the end');
  Texts.Delete(T, -100, 1, B); Check(TextIs(T, 'abcdx') & (B.len = 1),
    'Texts.Delete: from before the beginning');
  Texts.Delete(T, 100, 200, B); Check(TextIs(T, 'abcdx') & (B.len = 0),
    'Texts.Delete: after the end')
END TestTextsOutside;

(** The lengths and the positions in a text are in bytes of UTF-8 *)
PROCEDURE TestTexts;
VAR T: Texts.Text;
  F: Files.File;
  r: Files.Rider;
  W: Texts.Writer;
  R: Texts.Reader;
  S: Texts.Scanner;
  s: ARRAY 16 OF CHAR;
  i: INTEGER;
BEGIN NEW(T); Texts.Open(T, ''); Texts.OpenWriter(W);
  Texts.WriteString(W, 'Привет'); Texts.Append(T, W.buf);
  Check(T.len = 12, 'Texts.Write: length in bytes');
  Texts.WriteString(W, 'ёж'); Texts.Insert(T, 6, W.buf);
  i := 0; Texts.OpenReader(R, T, 0); Texts.Read(R, s[0]);
  WHILE ~R.eot & (i < LEN(s) - 1) DO INC(i); Texts.Read(R, s[i]) END;
  s[i] := 0X;
  Check(s = 'Приёжвет', 'Texts.Insert: letters that are not ASCII');
  Texts.Close(T, 'Regression.tmp');
  F := Files.Old('Regression.tmp'); Files.Set(r, F, 0);
  NEW(T); Texts.Load(r, T); Texts.OpenReader(R, T, 0); Texts.Read(R, s[0]);
  Check(s[0] = 'П', 'Texts.Load: text can be read');
  T := NIL; F := NIL; Files.Delete('Regression.tmp', i);
  NEW(T); Texts.Open(T, '');
  Texts.WriteInt(W, -2147483647 - 1, 0); Texts.Append(T, W.buf);
  Texts.OpenReader(R, T, 0); Texts.Read(R, s[0]);
  Check((s[0] = '-') & (T.len = 11), 'Texts.WriteInt: the least integer');
  NEW(T); Texts.Open(T, '');
  Texts.WriteString(W, '4294967297 -2147483648 876199.486518 3.5E-9 ');
  Texts.WriteString(W, '-0FFH 1.0E39 "abc" -');
  Texts.Append(T, W.buf); Texts.OpenScanner(S, T, 0);
  Texts.Scan(S); Check(S.class = Texts.Inval, 'Texts.Scan: too large integer');
  Texts.Scan(S);
  Check((S.class = Texts.Int) & (S.i = -2147483647 - 1),
    'Texts.Scan: the least integer');
  Texts.Scan(S);
  Check((S.class = Texts.Real) & (S.x = Reals.Val('876199.486518')),
    'Texts.Scan: the nearest real number');
  Texts.Scan(S);
  Check((S.class = Texts.Real) & (S.x = Reals.Val('3.5E-9')),
    'Texts.Scan: real number with an exponent');
  Texts.Scan(S);
  Check((S.class = Texts.Int) & (S.i = -255), 'Texts.Scan: negative hex');
  Texts.Scan(S); Check(S.class = Texts.Inval, 'Texts.Scan: too large real');
  Texts.Scan(S);
  Check((S.class = Texts.String) & (S.len = 3), 'Texts.Scan: length of string');
  Texts.Scan(S);
  Check((S.class = Texts.Char) & (S.c = '-'), 'Texts.Scan: minus at the end');
  TestTextsEnd; TestTextsEmpty; TestTextsWriterBuffer; TestTextsOutside
END TestTexts;

PROCEDURE TestAllCharacters;
VAR w1, d1: ARRAY 2 OF CHAR;
  w2, d2: ARRAY 3 OF CHAR;
  s1: ARRAY 2 OF SHORTCHAR;
  s2: ARRAY 3 OF SHORTCHAR;
  s3: ARRAY 4 OF SHORTCHAR;
  s4: ARRAY 5 OF SHORTCHAR;
  n: INTEGER;
  ok, half: BOOLEAN;
BEGIN ok := TRUE;
  FOR n := 1 TO 0FFFFH DO
    w1[0] := CHR(n); w1[1] := 0X;
    (* A half of a pair alone is not a character and becomes U+FFFD *)
    half := (0D800H <= n) & (n <= 0DFFFH);
    IF n < 80H THEN Utf8.Encode(w1, s1); ok := ok & Utf8.Done;
      Utf8.Decode(s1, d1)
    ELSIF n < 800H THEN Utf8.Encode(w1, s2); ok := ok & Utf8.Done;
      Utf8.Decode(s2, d1)
    ELSE Utf8.Encode(w1, s3); ok := ok & (Utf8.Done = ~half);
      Utf8.Decode(s3, d1)
    END;
    IF half THEN w1[0] := CHR(0FFFDH) END;
    ok := ok & Utf8.Done & (d1[0] = w1[0]) & (d1[1] = 0X)
  END;
  Check(ok, 'Utf8: characters up to U+FFFF');
  ok := TRUE;
  FOR n := 0 TO 0FFFFFH DO
    w2[0] := CHR(0D800H + n DIV 400H); w2[1] := CHR(0DC00H + n MOD 400H);
    w2[2] := 0X;
    Utf8.Encode(w2, s4); ok := ok & Utf8.Done & (ORD(s4[0]) DIV 8 = 30);
    Utf8.Decode(s4, d2);
    ok := ok & Utf8.Done & (d2[0] = w2[0]) & (d2[1] = w2[1]) & (d2[2] = 0X)
  END;
  Check(ok, 'Utf8: characters from U+10000')
END TestAllCharacters;

PROCEDURE CheckInvalid(a, b, c, d: INTEGER; name: ARRAY OF CHAR);
VAR s: ARRAY 5 OF SHORTCHAR;
  w: ARRAY 8 OF CHAR;
BEGIN
  s[0] := Utf8.ShortChr(a); s[1] := Utf8.ShortChr(b);
  s[2] := Utf8.ShortChr(c); s[3] := Utf8.ShortChr(d); s[4] := 0X;
  Utf8.Decode(s, w);
  Check(~Utf8.Done & (ORD(w[0]) = a) & (ORD(w[1]) = b), name)
END CheckInvalid;

PROCEDURE TestUtf8;
VAR s: ARRAY 5 OF SHORTCHAR;
  t: ARRAY 8 OF SHORTCHAR;
  w: ARRAY 3 OF CHAR;
  n: INTEGER;
BEGIN
  w[0] := CHR(0D83DH); w[1] := CHR(0DE00H); w[2] := 0X; (* U+1F600 *)
  Utf8.Encode(w, s);
  Check((ORD(s[0]) = 0F0H) & (ORD(s[1]) = 9FH) & (ORD(s[2]) = 98H) &
    (ORD(s[3]) = 80H) & (s[4] = 0X), 'Utf8.Encode: bytes of U+1F600');
  CheckInvalid(41H, 0D1H, 0, 0, 'Utf8.Decode: sequence is cut short');
  CheckInvalid(0C0H, 80H, 0, 0, 'Utf8.Decode: overlong sequence');
  CheckInvalid(80H, 41H, 0, 0, 'Utf8.Decode: unexpected continuation');
  CheckInvalid(0F4H, 90H, 80H, 80H, 'Utf8.Decode: code above U+10FFFF');
  CheckInvalid(0EDH, 0A0H, 80H, 0, 'Utf8.Decode: first half of a pair');
  CheckInvalid(0EDH, 0BFH, 0BFH, 0, 'Utf8.Decode: second half of a pair');
  w[0] := CHR(0DE00H); w[1] := CHR(0D83DH); w[2] := 0X; (* Wrong order *)
  Utf8.Encode(w, t);
  Check(~Utf8.Done & (ORD(t[0]) = 0EFH) & (ORD(t[1]) = 0BFH) &
    (ORD(t[2]) = 0BDH) & (ORD(t[3]) = 0EFH) & (ORD(t[4]) = 0BFH) &
    (ORD(t[5]) = 0BDH) & (t[6] = 0X), 'Utf8.Encode: halves in wrong order');
  w[0] := CHR(0D83DH); w[1] := CHR(0DE00H); (* A pair cut after its half *)
  Utf8.EncodeEx(w, 1, t, n);
  Check(~Utf8.Done & (n = 3) & (ORD(t[0]) = 0EFH) & (ORD(t[1]) = 0BFH) &
    (ORD(t[2]) = 0BDH) & (t[3] = 0X), 'Utf8.EncodeEx: a pair that is cut');
  TestAllCharacters
END TestUtf8;

BEGIN failed := 0;
  TestArgs; TestDir; TestFiles; TestInt; TestOut; TestRandom; TestReals;
  TestStrings; TestStrList; TestTexts; TestUtf8;
  IF failed = 0 THEN Out.String('All checks passed'); Out.Ln
  ELSE Platform.ExitOS(1)
  END
END Regression.
