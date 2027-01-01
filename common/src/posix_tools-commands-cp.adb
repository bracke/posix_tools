with Posix_Tools.Commands.Helpers;
with Posix_Tools.Commands.Usage_Messages;
with Posix_Tools.Commands.Operation_Reports;
with Posix_Tools.File_Operations.Copying;
with Posix_Tools.Host_Adapters.File_System;
with Posix_Tools.Host_Adapters.Path_Separators;

package body Posix_Tools.Commands.Cp is
   package Separators renames Posix_Tools.Host_Adapters.Path_Separators;
   use all type Posix_Tools.Commands.Usage_Messages.Usage_Message;
   use type Posix_Tools.File_Operations.Operation_Outcome;
   use type Posix_Tools.Host_Adapters.File_System.File_Kind;

   package FS renames Posix_Tools.Host_Adapters.File_System;

   procedure Run
     (Context : in out Posix_Tools.Commands.Contexts.Context'Class;
      Result  : out Posix_Tools.Commands.Results.Result)
   is
      type Link_Choice is (Unchosen, Follow_None, Follow_Operands, Follow_All);

      Recursive : Boolean := False;
      Preserve_Mode : Boolean := False;
      --  -P, -H, or -L, the last of them given.
      Links : Link_Choice := Unchosen;
      Verbose : Boolean := False;
      Force : Boolean := False;
      Interactive : Boolean := False;
      Ok       : Boolean := True;
      First    : Positive;
      Valid    : Boolean;
      Output   : Posix_Tools.Commands.Helpers.Output_Buffer;

      --  Copy Source to Destination, writing a diagnostic for each entry
      --  that could not be copied, and asking about each existing target
      --  under -i.
      procedure Copy (Source, Destination : String);

      procedure Copy (Source, Destination : String) is
         --  Without -H, -L, or -P, a recursive copy keeps the links in the
         --  tree as links, as -P has it; POSIX leaves the choice to the
         --  implementation, and BSD and GNU cp make this one. A copy that
         --  is not recursive follows its operands' links.
         Chosen  : constant Link_Choice :=
           (if Links /= Unchosen then Links elsif Recursive then Follow_None else Follow_All);
         Reports : Posix_Tools.Commands.Operation_Reports.Context_Observer (Context'Access);
         Outcome : Posix_Tools.File_Operations.Operation_Outcome;
      begin
         if Interactive then
            Reports.Prompt := Posix_Tools.Commands.Operation_Reports.Copy_Overwrite;
         end if;

         Posix_Tools.File_Operations.Copying.Copy_Path
           (Source,
            Destination,
            (Recursive      => Recursive,
             Preserve_Mode  => Preserve_Mode,
             Preserve_Links => Chosen in Follow_None | Follow_Operands),
            Reports,
            Outcome,
            (Follow_Source_Link => Chosen = Follow_Operands,
             Remove_Unwritable  => Force));

         if not Posix_Tools.File_Operations.Succeeded (Outcome) then
            Ok := False;
         elsif Verbose and then Outcome = Posix_Tools.File_Operations.Done then
            Posix_Tools.Commands.Helpers.Buffered_Put_Line
              (Output, Context,
               "'" & Posix_Tools.Commands.Helpers.Escape_Untrusted (Source) & "' -> '"
                 & Posix_Tools.Commands.Helpers.Escape_Untrusted (Destination) & "'");
         end if;
      end Copy;

      procedure Handle
        (Name   : Character;
         Value  : String;
         Result : in out Posix_Tools.Commands.Results.Result;
         Valid  : out Boolean);

      procedure Handle
        (Name   : Character;
         Value  : String;
         Result : in out Posix_Tools.Commands.Results.Result;
         Valid  : out Boolean)
      is
         pragma Unreferenced (Value, Result);
      begin
         case Name is
            when 'f' =>
               Force := True;
               Interactive := False;
            when 'i' =>
               Force := False;
               Interactive := True;
            when 'H' =>
               Links := Follow_Operands;
            when 'L' =>
               Links := Follow_All;
            when 'P' =>
               Links := Follow_None;
            when 'p' => Preserve_Mode := True;
            when 'R' | 'r' => Recursive := True;
            when others => Verbose := True;  --  -v
         end case;
         Valid := True;
      end Handle;

      procedure Parse is new Posix_Tools.Commands.Helpers.Parse_Options (Handle);
   begin
      if Posix_Tools.Commands.Helpers.Intercept_Extension (Context, Result) then
         return;
      end if;

      Parse (Context, Result, "fHiLPpRrv", "", First, Valid);
      if not Valid then
         return;
      end if;

      if First > Context.Argument_Count
        or else Context.Argument_Count - First + 1 < 2
      then
         Posix_Tools.Commands.Helpers.Usage_Error (Context, Result, Missing_Operand);
         return;
      end if;

      declare
         Count  : constant Natural := Context.Argument_Count - First + 1;
         Target : constant String := Context.Argument (Context.Argument_Count);
      begin
         if FS.Kind (Target) = FS.Directory then
            for I in First .. Context.Argument_Count - 1 loop
               Copy
                 (Context.Argument (I),
                  FS.Child_Path
                    (Target, Separators.Leaf_Name (Context.Argument (I))));
            end loop;
         elsif Count = 2 then
            Copy (Context.Argument (First), Target);
         else
            Posix_Tools.Commands.Helpers.Subject_Operational_Error
              (Context, Target, "posix_tools.diagnostic.file.not_directory", "not a directory");
            Ok := False;
         end if;
      end;
      Posix_Tools.Commands.Helpers.Flush_Output (Output, Context);
      Posix_Tools.Commands.Helpers.Finish (Context, Result, Ok);
   end Run;

end Posix_Tools.Commands.Cp;
