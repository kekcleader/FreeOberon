MODULE Fob;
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
IMPORT FoStrings, Builder, Config, Args, Strings, Out, Platform, Kernel;
(** Free Oberon Console Compiler. Part of Free Oberon IDE internal code *)

PROCEDURE Usage;
VAR s: ARRAY 256 OF CHAR;
BEGIN
  Out.String('Free Oberon Compiler version ');
  Out.String(Config.version); Out.Ln;
  Out.String('Copyright (c) 2017-'); Out.Int(Config.year, 0);
  Out.String(' by Arthur Yefimov and others.'); Out.Ln;
  Out.String('Fob uses Ofront+ and GCC (MinGW).'); Out.Ln; Out.Ln;
  Out.String('Usage:'); Out.Ln; Args.Get(0, s);
  Out.String('  '); Out.String(s);
  Out.String(' [options] sourceFile [Module:Variant ...]'); Out.Ln;
  Out.Ln;
  Out.String('Options:'); Out.Ln;
  Out.String('  -o file     Name of output executable file'); Out.Ln;
  Out.String('  --lang xx   Set interface language'); Out.Ln;
  Out.String('  --debug     Enable debug mode'); Out.Ln
END Usage;

PROCEDURE BuildErrorCallback(fname: ARRAY OF CHAR; col, line, error: INTEGER;
    msg: ARRAY OF CHAR);
BEGIN
  IF fname[0] # 0X THEN
    Out.String(fname);
    IF line >= 0 THEN
      Out.Char(':'); Out.Int(line, 0); Out.Char(':'); Out.Int(col, 0)
    END;
    Out.String(': ')
  END;
  Out.String('error: '); Out.String(msg); Out.Ln
END BuildErrorCallback;

PROCEDURE IsIdentChar(c: CHAR): BOOLEAN;
BEGIN
RETURN ('A' <= c) & (c <= 'Z') OR ('a' <= c) & (c <= 'z') OR
       ('0' <= c) & (c <= '9') OR (c = '_') END IsIdentChar;

(** Returns TRUE if `s` has the form Module:Variant, where both parts are
    identifiers. So C:\Dir\Prog.Mod and C:Prog.Mod are file names *)
PROCEDURE IsVariant(s: ARRAY OF CHAR): BOOLEAN;
VAR i, colon: INTEGER;
BEGIN i := 0;
  WHILE IsIdentChar(s[i]) DO INC(i) END;
  colon := i;
  IF s[i] = ':' THEN INC(i);
    WHILE IsIdentChar(s[i]) DO INC(i) END
  END ;
RETURN (colon # 0) & (s[colon] = ':') & (i # colon + 1) & (s[i] = 0X)
END IsVariant;

(** Reads the arguments of the command line.
     Returns 0 on success. Otherwise returns the number of an error and puts
    in `arg` the argument that is wrong *)
PROCEDURE ParseArgs(VAR mainFname, lang, outFname, arg: ARRAY OF CHAR): INTEGER;
VAR i, count, res: INTEGER;
  s: ARRAY 4096 OF CHAR;
BEGIN i := 1; count := Args.Count(); lang := 'en'; outFname[0] := 0X;
  mainFname[0] := 0X; arg[0] := 0X; res := 0; Builder.ClearVariants;
  WHILE (i <= count) & (res = 0) DO
    Args.Get(i, s);
    IF (s = '--lang') OR (s = '-o') OR (s = '--output') THEN
      IF i = count THEN res := 407 (* No value after the option *)
      ELSIF s = '--lang' THEN INC(i); Args.Get(i, lang);
        IF ~FoStrings.LangExists(lang) THEN (* No such language *)
          res := 409; Strings.Copy(lang, s); lang := 'en'
        END
      ELSE INC(i); Args.Get(i, outFname)
      END
    ELSIF s = '--debug' THEN Config.SetDebug(TRUE)
    ELSIF s[0] = '-' THEN res := 408 (* Unknown option *)
    ELSIF IsVariant(s) THEN Builder.AddVariant(s)
    ELSIF mainFname[0] # 0X THEN res := 406 (* Second source file *)
    ELSE Strings.Copy(s, mainFname)
    END;
    IF res # 0 THEN Strings.Copy(s, arg) END;
    INC(i)
  END
RETURN res END ParseArgs;

PROCEDURE Do;
VAR modules: Builder.Module;
  mainFname, modname, exename, errFname, lang, outFname: ARRAY 256 OF CHAR;
  arg: ARRAY 256 OF CHAR;
  variant: ARRAY 128 OF CHAR;
  s: ARRAY 512 OF CHAR;
  errLine, errCol, res: INTEGER;
  foreign, ok: BOOLEAN;
BEGIN ok := FALSE;
  res := ParseArgs(mainFname, lang, outFname, arg);
  IF res # 0 THEN
    FoStrings.SetLang(lang); FoStrings.MakeErrorStr(res, s);
    Strings.Append(': ', s); Strings.Append(arg, s);
    BuildErrorCallback('', -1, -1, res, s)
  ELSIF mainFname[0] = 0X THEN Usage
  ELSE
    FoStrings.SetLang(lang);
    Builder.SetWorkDir(mainFname);
    Builder.GetModuleName(mainFname, modname);
    modules := Builder.UsedModuleList(modname, mainFname,
      errFname, errLine, errCol, foreign, res);
    IF foreign THEN res := 402 END;
    IF res # 0 THEN
      FoStrings.MakeErrorStr(res, s);
      BuildErrorCallback(errFname, -1, -1, res, s)
    ELSE res := Builder.CheckVariants(variant);
      IF res # 0 THEN
        FoStrings.MakeErrorStr(res, s);
        Strings.Append(': ', s); Strings.Append(variant, s);
        BuildErrorCallback('', -1, -1, res, s)
      ELSE ok := Builder.CompileAll(modules, exename, TRUE,
          BuildErrorCallback, outFname)
      END
    END
  END;
  IF ~ok THEN Platform.ExitOS(1) END
END Do;

BEGIN
  IF Args.Count() = 0 THEN Usage ELSE Do END
END Fob.
