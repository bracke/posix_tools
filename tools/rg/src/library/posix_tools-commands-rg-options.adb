with Posix_Tools.Commands.Rg.Encodings;
package body Posix_Tools.Commands.Rg.Options is
   use Ada.Strings.Unbounded;
   use type Posix_Tools.Commands.Rg.Rendering.Result_Mode;
   use type Posix_Tools.Commands.Rg.Input.Read_Outcome;

   Inline_Pattern : constant Character := 'E';
   File_Pattern   : constant Character := 'F';

   function Takes_Value (Option : String) return Boolean is
     (Option in
          "--dfa-size-limit"
        | "--regex-size-limit"
        | "--pre"
        | "--pre-glob"
        | "--generate"
        | "--hyperlink-format"
        | "--hostname-bin"
        | "--engine"
        | "--max-columns"
        | "--field-match-separator"
        | "--field-context-separator"
        | "--path-separator"
        | "--threads"
        | "--encoding"
        | "--color"
        | "--colors"
        | "--sort"
        | "--sortr"
        | "--type-add"
        | "--type-clear"
        | "--type"
        | "--type-not"
        | "--file"
        | "--regexp"
        | "--glob"
        | "--iglob"
        | "--replace"
        | "--ignore-file"
        | "--max-depth"
        | "--maxdepth"
        | "--max-filesize"
        | "--max-count"
        | "--after-context"
        | "--before-context"
        | "--context"
        | "--context-separator"
        | "-E" | "-j" | "-e" | "-f" | "-g" | "-t" | "-T" | "-m" | "-r" | "-A" | "-B" | "-C");

   function Configuration_Disabled (Arguments : Posix_Tools.Arguments.Vector) return Boolean is
      Index : Positive := 1;
   begin
      while Index <= Natural (Arguments.Length) loop
         declare
            Argument : constant String := Arguments.Element (Index);
         begin
            if Argument = "--" then
               return False;
            elsif Argument = "--no-config" then
               return True;
            elsif Takes_Value (Argument) then
               Index := Index + 1;
            elsif Argument'Length > 1 and then Argument (Argument'First) = '-'
              and then Argument (Argument'First + 1) /= '-'
            then
               for Position in Argument'First + 1 .. Argument'Last loop
                  if Takes_Value ("-" & Argument (Position)) then
                     if Position = Argument'Last then
                        Index := Index + 1;
                     end if;
                     exit;
                  end if;
               end loop;
            end if;
         end;
         Index := Index + 1;
      end loop;
      return False;
   end Configuration_Disabled;

   procedure Parse
     (Context : in out Posix_Tools.Commands.Contexts.Context'Class;
      Config  : out Invocation;
      Outcome : out Parse_Outcome)
   is
   begin
      Parse (Context, Context.Argument_Vector, Config, Outcome);
   end Parse;

   procedure Parse
     (Context   : in out Posix_Tools.Commands.Contexts.Context'Class;
      Arguments : Posix_Tools.Arguments.Vector;
      Config    : out Invocation;
      Outcome   : out Parse_Outcome)
   is
      Argument_Count       : constant Natural := Natural (Arguments.Length);
      Operands             : Posix_Tools.Arguments.Vector;
      Has_Explicit_Pattern : Boolean := False;
      Before_Context_Set   : Boolean := False;
      After_Context_Set    : Boolean := False;
      Options_Ended        : Boolean := False;
      Index                : Positive := 1;

      procedure Advance_Value (Option : String) is
      begin
         pragma Assert (Takes_Value (Option));
         Index := Index + 1;
      end Advance_Value;

      procedure Fail (Text : String);
      procedure Set_Max_Count (Text : String);
      procedure Set_Max_Columns (Text : String);
      procedure Set_Max_Depth (Text : String);
      procedure Set_Max_File_Size (Text : String);
      procedure Set_Threads (Text : String);
      procedure Set_Sort (Text : String; Descending : Boolean);
      procedure Set_Color (Text : String);
      procedure Set_Generation (Text : String);
      procedure Set_Hyperlink (Text : String);
      procedure Add_Color_Rule (Text : String);
      procedure Set_Context_Count
        (Text        : String;
         Option_Name : String;
         Before      : Boolean;
         After       : Boolean;
         Specific    : Boolean);
      procedure Take_Type (Name : String; Include : Boolean);
      procedure Add_Type (Definition : String);
      procedure Clear_Type (Name : String);
      procedure Take_Pattern_File (Path : String);
      procedure Take_Pattern (Text : String);
      procedure Increase_Unrestricted;
      function Load_Pattern_File (Path : String) return Boolean;
      function Starts_With (Value, Prefix : String) return Boolean;

      function Starts_With (Value, Prefix : String) return Boolean is
        (Value'Length >= Prefix'Length
         and then Value (Value'First .. Value'First + Prefix'Length - 1) = Prefix);

      procedure Fail (Text : String) is
      begin
         Config.Error_Text.Append
           (Posix_Tools.Commands.Rg.Diagnostics.Localized (Context, Text));
         Outcome := Parse_Error;
      end Fail;

      procedure Increase_Unrestricted is
      begin
         if Config.Unrestricted < 3 then
            Config.Unrestricted := Config.Unrestricted + 1;
            case Config.Unrestricted is
               when 1 =>
                  Config.Ignore_Files := False;
               when 2 =>
                  Config.Hidden := True;
               when 3 =>
                  Config.Binary_Mode := Posix_Tools.Commands.Rg.Search.Search_Binary;
               when others =>
                  null;
            end case;
         end if;
      end Increase_Unrestricted;

      procedure Set_Color (Text : String) is
      begin
         if Text = "auto" then
            Config.Color_Output := Posix_Tools.Commands.Rg.Rendering.Color_Automatic;
         elsif Text in "always" | "ansi" then
            Config.Color_Output := Posix_Tools.Commands.Rg.Rendering.Color_Always;
         elsif Text = "never" then
            Config.Color_Output := Posix_Tools.Commands.Rg.Rendering.Color_Never;
         else
            Fail ("invalid value for --color: " & Text);
         end if;
      end Set_Color;

      procedure Set_Generation (Text : String) is
      begin
         if Text = "man" then
            Config.Generate := Man_Page;
         elsif Text = "complete-bash" then
            Config.Generate := Bash_Completion;
         elsif Text = "complete-zsh" then
            Config.Generate := Zsh_Completion;
         elsif Text = "complete-fish" then
            Config.Generate := Fish_Completion;
         elsif Text = "complete-powershell" then
            Config.Generate := PowerShell_Completion;
         else
            Fail ("invalid value for --generate: " & Text);
            return;
         end if;
         Outcome := Show_Generated;
      end Set_Generation;

      procedure Set_Hyperlink (Text : String) is
         function Contains (Needle : String) return Boolean is
         begin
            if Needle'Length > Text'Length then
               return False;
            end if;
            for Position in Text'First .. Text'Last - Needle'Length + 1 loop
               if Text (Position .. Position + Needle'Length - 1) = Needle then
                  return True;
               end if;
            end loop;
            return False;
         end Contains;
      begin
         if Text in "" | "none" then
            Config.Hyperlink := Null_Unbounded_String;
         elsif Text in "default" | "file" then
            Config.Hyperlink := To_Unbounded_String ("file://{host}{path}");
         elsif Text = "grep+" then
            Config.Hyperlink := To_Unbounded_String ("grep+://{path}:{line}");
         elsif Text = "kitty" then
            Config.Hyperlink := To_Unbounded_String ("file://{host}{path}#{line}");
         elsif Text = "macvim" then
            Config.Hyperlink := To_Unbounded_String
              ("mvim://open?url=file://{path}&line={line}&column={column}");
         elsif Text = "textmate" then
            Config.Hyperlink := To_Unbounded_String
              ("txmt://open?url=file://{path}&line={line}&column={column}");
         elsif Text in "vscode" | "vscode-insiders" | "vscodium" | "cursor" then
            Config.Hyperlink := To_Unbounded_String
              (Text & "://file{path}:{line}:{column}");
         elsif not Contains ("{path}") then
            Fail ("hyperlink format must contain {path}");
         else
            Config.Hyperlink := To_Unbounded_String (Text);
         end if;
      end Set_Hyperlink;

      procedure Add_Color_Rule (Text : String) is
         Success : Boolean;
         Message : Unbounded_String;
      begin
         Posix_Tools.Commands.Rg.Colors.Apply
           (Config.Colors, Text, Success, Message);
         if not Success then
            Fail (To_String (Message));
         end if;
      end Add_Color_Rule;

      procedure Take_Pattern (Text : String) is
      begin
         Config.Pattern_Sources.Append (Inline_Pattern & Text);
         Has_Explicit_Pattern := True;
      end Take_Pattern;

      procedure Take_Pattern_File (Path : String) is
      begin
         Config.Pattern_Sources.Append (File_Pattern & Path);
         Has_Explicit_Pattern := True;
      end Take_Pattern_File;

      procedure Take_Type (Name : String; Include : Boolean) is
         Known : constant Boolean :=
           (if Include
            then Posix_Tools.Commands.Rg.Types.Include_Type (Config.File_Types, Name)
            else Posix_Tools.Commands.Rg.Types.Exclude_Type (Config.File_Types, Name));
      begin
         if not Known then
            Fail ("unrecognized file type: " & Name);
         end if;
      end Take_Type;

      procedure Add_Type (Definition : String) is
      begin
         if not Posix_Tools.Commands.Rg.Types.Add_Type (Config.File_Types, Definition) then
            Fail ("invalid file type definition: " & Definition);
         end if;
      end Add_Type;

      procedure Clear_Type (Name : String) is
      begin
         if not Posix_Tools.Commands.Rg.Types.Clear_Type (Config.File_Types, Name) then
            Fail ("unrecognized file type: " & Name);
         end if;
      end Clear_Type;

      function Load_Pattern_File (Path : String) return Boolean is
         Reader : Posix_Tools.Commands.Rg.Input.Reader;
         Line   : Unbounded_String;
         Opened : Boolean;
         Closed : Boolean;
      begin
         Posix_Tools.Commands.Rg.Input.Open
           (Reader, Path, Posix_Tools.Commands.Rg.Input.No_Encoding, Opened);
         if not Opened then
            Fail ("cannot read pattern file: " & Path);
            return False;
         end if;

         loop
            declare
               Terminated : Boolean;
               Status     : Posix_Tools.Commands.Rg.Input.Read_Outcome;
            begin
               Posix_Tools.Commands.Rg.Input.Next
                 (Reader, Context, Line, Terminated, Status);
               pragma Unreferenced (Terminated);

               case Status is
                  when Posix_Tools.Commands.Rg.Input.Line_Available =>
                     declare
                        Text : constant String := To_String (Line);
                     begin
                        if Text'Length > 0 and then Text (Text'Last) = ASCII.CR then
                           Config.Pattern_Texts.Append (Text (Text'First .. Text'Last - 1));
                        else
                           Config.Pattern_Texts.Append (Text);
                        end if;
                     end;
                  when Posix_Tools.Commands.Rg.Input.End_Of_Input =>
                     exit;
                  when Posix_Tools.Commands.Rg.Input.Read_Failed =>
                     Fail ("cannot read pattern file: " & Path);
                     exit;
                  when Posix_Tools.Commands.Rg.Input.Line_Too_Long =>
                     Fail ("pattern exceeds the 4 MiB limit in file: " & Path);
                     exit;
               end case;
            end;
         end loop;

         Posix_Tools.Commands.Rg.Input.Close (Reader, Closed);
         if not Closed and then Outcome /= Parse_Error then
            Fail ("cannot close pattern file: " & Path);
         end if;
         return Outcome /= Parse_Error;
      end Load_Pattern_File;

      procedure Set_Max_Depth (Text : String) is
         Value : Long_Long_Integer;
      begin
         if Text'Length = 0
           or else (for some Item of Text => Item not in '0' .. '9')
         then
            Fail ("invalid value for --max-depth: " & Text);
            return;
         end if;

         Value := Long_Long_Integer'Value (Text);
         if Value > Long_Long_Integer (Natural'Last) then
            Fail ("value is too large for --max-depth: " & Text);
         else
            Config.Depth_Limit := Natural (Value);
         end if;
      exception
         when Constraint_Error =>
            Fail ("value is too large for --max-depth: " & Text);
      end Set_Max_Depth;

      procedure Set_Max_Count (Text : String) is
         Value : Long_Long_Integer;
      begin
         if Text'Length = 0
           or else (for some Item of Text => Item not in '0' .. '9')
         then
            Fail ("invalid value for --max-count: " & Text);
            return;
         end if;

         Value := Long_Long_Integer'Value (Text);
         if Value > Long_Long_Integer (Natural'Last) then
            Fail ("value is too large for --max-count: " & Text);
         else
            Config.Match_Limit := Natural (Value);
         end if;
      exception
         when Constraint_Error =>
            Fail ("value is too large for --max-count: " & Text);
      end Set_Max_Count;

      procedure Set_Max_Columns (Text : String) is
         Value : Long_Long_Integer;
      begin
         if Text'Length = 0
           or else (for some Item of Text => Item not in '0' .. '9')
         then
            Fail ("invalid value for --max-columns: " & Text);
            return;
         end if;
         Value := Long_Long_Integer'Value (Text);
         if Value > Long_Long_Integer (Natural'Last) then
            Fail ("value is too large for --max-columns: " & Text);
         else
            Config.Column_Limit := (if Value = 0 then Natural'Last else Natural (Value));
         end if;
      exception
         when Constraint_Error =>
            Fail ("value is too large for --max-columns: " & Text);
      end Set_Max_Columns;

      procedure Set_Threads (Text : String) is
         Value : Long_Long_Integer;
      begin
         if Text'Length = 0
           or else (for some Item of Text => Item not in '0' .. '9')
         then
            Fail ("invalid value for --threads: " & Text);
            return;
         end if;

         Value := Long_Long_Integer'Value (Text);
         if Value > Long_Long_Integer (Natural'Last) then
            Fail ("value is too large for --threads: " & Text);
         else
            Config.Worker_Count := Natural (Value);
         end if;
      exception
         when Constraint_Error =>
            Fail ("value is too large for --threads: " & Text);
      end Set_Threads;

      procedure Set_Context_Count
        (Text        : String;
         Option_Name : String;
         Before      : Boolean;
         After       : Boolean;
         Specific    : Boolean)
      is
         Value : Long_Long_Integer;
      begin
         if Text'Length = 0
           or else (for some Item of Text => Item not in '0' .. '9')
         then
            Fail ("invalid value for " & Option_Name & ": " & Text);
            return;
         end if;

         Value := Long_Long_Integer'Value (Text);
         if Value > Long_Long_Integer (Natural'Last) then
            Fail ("value is too large for " & Option_Name & ": " & Text);
         else
            Config.Passthrough := False;
            if Before and then (Specific or else not Before_Context_Set) then
               Config.Before_Lines := Natural (Value);
            end if;
            if After and then (Specific or else not After_Context_Set) then
               Config.After_Lines := Natural (Value);
            end if;
            Before_Context_Set := Before_Context_Set or else (Specific and then Before);
            After_Context_Set := After_Context_Set or else (Specific and then After);
         end if;
      exception
         when Constraint_Error =>
            Fail ("value is too large for " & Option_Name & ": " & Text);
      end Set_Context_Count;

      procedure Set_Max_File_Size (Text : String) is
         Last_Digit : Integer := Text'Last;
         Multiplier : Long_Long_Integer := 1;
         Value      : Long_Long_Integer;
      begin
         if Text'Length = 0 then
            Fail ("invalid value for --max-filesize: " & Text);
            return;
         end if;

         case Text (Text'Last) is
            when 'K' =>
               Multiplier := 1024;
               Last_Digit := Last_Digit - 1;
            when 'M' =>
               Multiplier := 1024 * 1024;
               Last_Digit := Last_Digit - 1;
            when 'G' =>
               Multiplier := 1024 * 1024 * 1024;
               Last_Digit := Last_Digit - 1;
            when others =>
               null;
         end case;

         if Last_Digit < Text'First
           or else (for some Index in Text'First .. Last_Digit => Text (Index) not in '0' .. '9')
         then
            Fail ("invalid value for --max-filesize: " & Text);
            return;
         end if;

         Value := Long_Long_Integer'Value (Text (Text'First .. Last_Digit));
         if Value > Long_Long_Integer'Last / Multiplier then
            Fail ("value is too large for --max-filesize: " & Text);
         else
            Config.File_Size_Limit := Value * Multiplier;
         end if;
      exception
         when Constraint_Error =>
            Fail ("value is too large for --max-filesize: " & Text);
      end Set_Max_File_Size;

      procedure Set_Byte_Limit
        (Text        : String;
         Option_Name : String;
         Target      : in out Natural)
      is
         Last_Digit : Integer := Text'Last;
         Multiplier : Long_Long_Integer := 1;
         Value      : Long_Long_Integer;
      begin
         if Text'Length = 0 then
            Fail ("invalid value for " & Option_Name & ": " & Text);
            return;
         end if;
         case Text (Text'Last) is
            when 'K' | 'k' =>
               Multiplier := 1024;
               Last_Digit := Last_Digit - 1;
            when 'M' | 'm' =>
               Multiplier := 1024 * 1024;
               Last_Digit := Last_Digit - 1;
            when 'G' | 'g' =>
               Multiplier := 1024 * 1024 * 1024;
               Last_Digit := Last_Digit - 1;
            when others =>
               null;
         end case;
         if Last_Digit < Text'First
           or else (for some I in Text'First .. Last_Digit => Text (I) not in '0' .. '9')
         then
            Fail ("invalid value for " & Option_Name & ": " & Text);
            return;
         end if;
         Value := Long_Long_Integer'Value (Text (Text'First .. Last_Digit));
         if Value > Long_Long_Integer (Natural'Last) / Multiplier then
            Fail ("value is too large for " & Option_Name & ": " & Text);
         else
            Target := Natural (Value * Multiplier);
         end if;
      exception
         when Constraint_Error =>
            Fail ("value is too large for " & Option_Name & ": " & Text);
      end Set_Byte_Limit;

      procedure Set_Sort (Text : String; Descending : Boolean) is
      begin
         if Text = "none" then
            Config.Ordering := Posix_Tools.Commands.Rg.Traversal.Unsorted;
         elsif Text = "path" then
            Config.Ordering :=
              (if Descending
               then Posix_Tools.Commands.Rg.Traversal.Path_Descending
               else Posix_Tools.Commands.Rg.Traversal.Path_Ascending);
         elsif Text = "modified" then
            Config.Ordering :=
              (if Descending
               then Posix_Tools.Commands.Rg.Traversal.Modified_Descending
               else Posix_Tools.Commands.Rg.Traversal.Modified_Ascending);
         elsif Text = "accessed" then
            Config.Ordering :=
              (if Descending
               then Posix_Tools.Commands.Rg.Traversal.Accessed_Descending
               else Posix_Tools.Commands.Rg.Traversal.Accessed_Ascending);
         elsif Text = "created" then
            Config.Ordering :=
              (if Descending
               then Posix_Tools.Commands.Rg.Traversal.Created_Descending
               else Posix_Tools.Commands.Rg.Traversal.Created_Ascending);
         else
            Fail ("invalid value for --sort: " & Text);
         end if;
      end Set_Sort;

      procedure Set_Encoding (Text : String) is
         Mode : Posix_Tools.Commands.Rg.Encodings.Encoding_Mode;
      begin
         if Posix_Tools.Commands.Rg.Encodings.Resolve_Label (Text, Mode) then
            Config.Input_Encoding := Mode;
         else
            Fail ("unknown encoding: " & Text);
         end if;
      end Set_Encoding;
   begin
      Config := (others => <>);
      Outcome := Search_Ready;

      while Index <= Argument_Count loop
         declare
            Argument : constant String := Arguments.Element (Index);
         begin
            if not Options_Ended and then Argument = "--" then
               Options_Ended := True;
            elsif not Options_Ended and then Argument = "--help" then
               Outcome := Show_Help;
               return;
            elsif not Options_Ended and then Argument = "--version" then
               Outcome := Show_Version;
               return;
            elsif not Options_Ended and then Argument = "--fixed-strings" then
               Config.Fixed := True;
            elsif not Options_Ended and then Argument = "--no-fixed-strings" then
               Config.Fixed := False;
            elsif not Options_Ended and then Argument = "--files" then
               Config.List_Files := True;
               Config.List_Types := False;
            elsif not Options_Ended and then Argument = "--stats" then
               Config.Show_Statistics := True;
            elsif not Options_Ended and then Argument = "--no-stats" then
               Config.Show_Statistics := False;
            elsif not Options_Ended and then Argument = "--json" then
               Config.Json := True;
            elsif not Options_Ended and then Argument = "--no-json" then
               Config.Json := False;
            elsif not Options_Ended and then Argument = "--include-zero" then
               Config.Include_Zero := True;
            elsif not Options_Ended and then Argument = "--no-include-zero" then
               Config.Include_Zero := False;
            elsif not Options_Ended and then Argument in "--passthru" | "--passthrough" then
               Config.Passthrough := True;
               Config.Before_Lines := 0;
               Config.After_Lines := 0;
               Before_Context_Set := False;
               After_Context_Set := False;
            elsif not Options_Ended and then Argument = "--no-passthru" then
               Config.Passthrough := False;
            elsif not Options_Ended and then Argument = "--crlf" then
               Config.Crlf_Mode := True;
            elsif not Options_Ended and then Argument = "--no-crlf" then
               Config.Crlf_Mode := False;
            elsif not Options_Ended and then Argument = "--stop-on-nonmatch" then
               Config.Stop_Nonmatch := True;
               Config.Multi_Record := False;
            elsif not Options_Ended and then Argument = "--no-stop-on-nonmatch" then
               Config.Stop_Nonmatch := False;
            elsif not Options_Ended and then Argument = "--mmap" then
               Config.Mmap_Allowed := True;
            elsif not Options_Ended and then Argument = "--no-mmap" then
               Config.Mmap_Allowed := False;
            elsif not Options_Ended and then Argument = "--line-buffered" then
               Config.Line_Buffered := True;
            elsif not Options_Ended and then Argument in "--no-line-buffered" | "--block-buffered" then
               Config.Line_Buffered := False;
            elsif not Options_Ended and then Argument = "--no-block-buffered" then
               Config.Line_Buffered := True;
            elsif not Options_Ended and then Argument = "--no-config" then
               null;
            elsif not Options_Ended and then Argument = "--unicode" then
               Config.Unicode := True;
            elsif not Options_Ended and then Argument = "--no-unicode" then
               Config.Unicode := False;
            elsif not Options_Ended and then Argument = "--pcre2-version" then
               Fail ("PCRE2 is not available; rg uses the native regexp engine");
               return;
            elsif not Options_Ended
              and then Argument in "--pcre2" | "--auto-hybrid-regex" | "--no-pcre2-unicode"
            then
               Fail ("PCRE2-compatible matching is not available");
               return;
            elsif not Options_Ended and then Argument in "--no-pcre2" | "--no-auto-hybrid-regex" then
               null;
            elsif not Options_Ended and then Argument = "--pcre2-unicode" then
               Fail ("--pcre2-unicode requires PCRE2, which is not available");
               return;
            elsif not Options_Ended and then Argument = "--dfa-size-limit" then
               if Index = Argument_Count then
                  Fail ("option requires an argument: --dfa-size-limit");
                  return;
               end if;
               Advance_Value (Argument);
               Set_Byte_Limit (Arguments.Element (Index), Argument, Config.DFA_Bytes);
            elsif not Options_Ended and then Argument = "--regex-size-limit" then
               if Index = Argument_Count then
                  Fail ("option requires an argument: --regex-size-limit");
                  return;
               end if;
               Advance_Value (Argument);
               Set_Byte_Limit (Arguments.Element (Index), Argument, Config.Regex_Bytes);
            elsif not Options_Ended and then Starts_With (Argument, "--dfa-size-limit=") then
               Set_Byte_Limit
                 (Argument (Argument'First + 17 .. Argument'Last),
                  "--dfa-size-limit", Config.DFA_Bytes);
            elsif not Options_Ended and then Starts_With (Argument, "--regex-size-limit=") then
               Set_Byte_Limit
                 (Argument (Argument'First + 19 .. Argument'Last),
                  "--regex-size-limit", Config.Regex_Bytes);
            elsif not Options_Ended and then Argument = "--search-zip" then
               Config.Search_Compressed := True;
            elsif not Options_Ended and then Argument = "--pre" then
               if Index = Argument_Count then
                  Fail ("option requires an argument: --pre");
                  return;
               end if;
               Advance_Value (Argument);
               Config.Pre_Command := To_Unbounded_String (Arguments.Element (Index));
            elsif not Options_Ended and then Starts_With (Argument, "--pre=") then
               Config.Pre_Command := To_Unbounded_String
                 (Argument (Argument'First + 6 .. Argument'Last));
            elsif not Options_Ended and then Argument = "--no-pre" then
               Config.Pre_Command := Null_Unbounded_String;
            elsif not Options_Ended and then Argument = "--pre-glob" then
               if Index = Argument_Count then
                  Fail ("option requires an argument: --pre-glob");
                  return;
               end if;
               Advance_Value (Argument);
               Config.Pre_Glob_Texts.Append (Arguments.Element (Index));
            elsif not Options_Ended and then Starts_With (Argument, "--pre-glob=") then
               Config.Pre_Glob_Texts.Append
                 (Argument (Argument'First + 11 .. Argument'Last));
            elsif not Options_Ended and then Argument = "--generate" then
               if Index = Argument_Count then
                  Fail ("option requires an argument: --generate");
                  return;
               end if;
               Advance_Value (Argument);
               Set_Generation (Arguments.Element (Index));
               return;
            elsif not Options_Ended and then Starts_With (Argument, "--generate=") then
               Set_Generation (Argument (Argument'First + 11 .. Argument'Last));
               return;
            elsif not Options_Ended and then Argument = "--hyperlink-format" then
               if Index = Argument_Count then
                  Fail ("option requires an argument: --hyperlink-format");
                  return;
               end if;
               Advance_Value (Argument);
               Set_Hyperlink (Arguments.Element (Index));
            elsif not Options_Ended and then Starts_With (Argument, "--hyperlink-format=") then
               Set_Hyperlink (Argument (Argument'First + 19 .. Argument'Last));
            elsif not Options_Ended and then Argument = "--hostname-bin" then
               if Index = Argument_Count then
                  Fail ("option requires an argument: --hostname-bin");
                  return;
               end if;
               Advance_Value (Argument);
               Config.Hostname_Program := To_Unbounded_String (Arguments.Element (Index));
            elsif not Options_Ended and then Starts_With (Argument, "--hostname-bin=") then
               Config.Hostname_Program := To_Unbounded_String
                 (Argument (Argument'First + 15 .. Argument'Last));
            elsif not Options_Ended and then Argument = "--no-search-zip" then
               Config.Search_Compressed := False;
            elsif not Options_Ended and then Argument = "--require-git" then
               Config.Git_Required := True;
            elsif not Options_Ended and then Argument = "--no-require-git" then
               Config.Git_Required := False;
            elsif not Options_Ended and then Argument = "--ignore-global" then
               Config.Global_Ignore := True;
            elsif not Options_Ended and then Argument = "--ignore-exclude" then
               Config.Repository_Exclude := True;
            elsif not Options_Ended and then Argument = "--messages" then
               Config.Show_Messages := True;
            elsif not Options_Ended and then Argument = "--no-messages" then
               Config.Show_Messages := False;
            elsif not Options_Ended and then Argument = "--ignore-messages" then
               Config.Show_Ignore_Messages := True;
            elsif not Options_Ended and then Argument = "--no-ignore-messages" then
               Config.Show_Ignore_Messages := False;
            elsif not Options_Ended and then Argument = "--no-ignore-exclude" then
               Config.Repository_Exclude := False;
            elsif not Options_Ended and then Argument = "--no-ignore-global" then
               Config.Global_Ignore := False;
            elsif not Options_Ended and then Argument = "--engine" then
               if Index = Argument_Count then
                  Fail ("option requires an argument: --engine");
                  return;
               end if;
               Advance_Value (Argument);
               if Arguments.Element (Index) /= "default" then
                  Fail ("unsupported regex engine: " & Arguments.Element (Index));
                  return;
               end if;
            elsif not Options_Ended and then Argument'Length >= 9
              and then Argument (Argument'First .. Argument'First + 8) = "--engine="
            then
               if Argument (Argument'First + 9 .. Argument'Last) /= "default" then
                  Fail ("unsupported regex engine: " & Argument (Argument'First + 9 .. Argument'Last));
                  return;
               end if;
            elsif not Options_Ended and then Argument = "--pretty" then
               Config.Color_Output := Posix_Tools.Commands.Rg.Rendering.Color_Always;
               Config.Heading_Mode := Enabled;
               Config.Line_Numbers := Enabled;
            elsif not Options_Ended and then Argument = "--no-pretty" then
               Config.Color_Output := Posix_Tools.Commands.Rg.Rendering.Color_Automatic;
               Config.Heading_Mode := Automatic;
            elsif not Options_Ended and then Argument = "--vimgrep" then
               Config.File_Names := Enabled;
               Config.Line_Numbers := Enabled;
               Config.Column_Number := True;
               Config.Heading_Mode := Disabled;
            elsif not Options_Ended and then Argument = "--no-vimgrep" then
               Config.Column_Number := False;
            elsif not Options_Ended and then Argument = "--byte-offset" then
               Config.Byte_Offset := True;
            elsif not Options_Ended and then Argument = "--no-byte-offset" then
               Config.Byte_Offset := False;
            elsif not Options_Ended and then Argument = "--trim" then
               Config.Trim_Lines := True;
            elsif not Options_Ended and then Argument = "--no-trim" then
               Config.Trim_Lines := False;
            elsif not Options_Ended and then Argument = "--max-columns" then
               if Index = Argument_Count then
                  Fail ("option requires an argument: --max-columns");
                  return;
               end if;
               Advance_Value (Argument);
               Set_Max_Columns (Arguments.Element (Index));
               if Outcome = Parse_Error then
                  return;
               end if;
            elsif not Options_Ended and then Argument'Length >= 14
              and then Argument (Argument'First .. Argument'First + 13) = "--max-columns="
            then
               Set_Max_Columns (Argument (Argument'First + 14 .. Argument'Last));
               if Outcome = Parse_Error then
                  return;
               end if;
            elsif not Options_Ended and then Argument = "--max-columns-preview" then
               Config.Column_Preview := True;
            elsif not Options_Ended and then Argument = "--no-max-columns-preview" then
               Config.Column_Preview := False;
            elsif not Options_Ended and then Argument = "--sort-files" then
               Config.Ordering := Posix_Tools.Commands.Rg.Traversal.Path_Ascending;
            elsif not Options_Ended and then Argument = "--no-sort-files" then
               Config.Ordering := Posix_Tools.Commands.Rg.Traversal.Unsorted;
            elsif not Options_Ended and then Argument = "--field-match-separator" then
               if Index = Argument_Count then
                  Fail ("option requires an argument: --field-match-separator");
                  return;
               end if;
               Advance_Value (Argument);
               Config.Match_Separator := To_Unbounded_String (Arguments.Element (Index));
            elsif not Options_Ended and then Argument'Length >= 24
              and then Argument (Argument'First .. Argument'First + 23) = "--field-match-separator="
            then
               Config.Match_Separator :=
                 To_Unbounded_String (Argument (Argument'First + 24 .. Argument'Last));
            elsif not Options_Ended and then Argument = "--field-context-separator" then
               if Index = Argument_Count then
                  Fail ("option requires an argument: --field-context-separator");
                  return;
               end if;
               Advance_Value (Argument);
               Config.Context_Field_Separator := To_Unbounded_String (Arguments.Element (Index));
            elsif not Options_Ended and then Argument'Length >= 26
              and then Argument (Argument'First .. Argument'First + 25) = "--field-context-separator="
            then
               Config.Context_Field_Separator :=
                 To_Unbounded_String (Argument (Argument'First + 26 .. Argument'Last));
            elsif not Options_Ended and then Argument = "--path-separator" then
               if Index = Argument_Count then
                  Fail ("option requires an argument: --path-separator");
                  return;
               end if;
               Advance_Value (Argument);
               if Arguments.Element (Index)'Length /= 1 then
                  Fail ("--path-separator must be exactly one byte");
                  return;
               end if;
               Config.Output_Path_Separator := Arguments.Element (Index) (Arguments.Element (Index)'First);
               Config.Path_Separator_Set := True;
            elsif not Options_Ended and then Argument'Length >= 17
              and then Argument (Argument'First .. Argument'First + 16) = "--path-separator="
            then
               if Argument'Length /= 18 then
                  Fail ("--path-separator must be exactly one byte");
                  return;
               end if;
               Config.Output_Path_Separator := Argument (Argument'Last);
               Config.Path_Separator_Set := True;
            elsif not Options_Ended
              and then (Argument = "--threads" or else Argument = "-j")
            then
               if Index = Argument_Count then
                  Fail ("option requires an argument: " & Argument);
                  return;
               end if;
               Advance_Value (Argument);
               Set_Threads (Arguments.Element (Index));
               if Outcome = Parse_Error then
                  return;
               end if;
            elsif not Options_Ended and then Argument'Length >= 10
              and then Argument (Argument'First .. Argument'First + 9) = "--threads="
            then
               Set_Threads (Argument (Argument'First + 10 .. Argument'Last));
               if Outcome = Parse_Error then
                  return;
               end if;
            elsif not Options_Ended and then Argument = "--debug" then
               Config.Logging := Posix_Tools.Commands.Rg.Diagnostics.Debug_Logging;
            elsif not Options_Ended and then Argument = "--trace" then
               Config.Logging := Posix_Tools.Commands.Rg.Diagnostics.Trace_Logging;
            elsif not Options_Ended
              and then (Argument = "--encoding" or else Argument = "-E")
            then
               if Index = Argument_Count then
                  Fail ("option requires an argument: " & Argument);
                  return;
               end if;
               Advance_Value (Argument);
               Set_Encoding (Arguments.Element (Index));
               if Outcome = Parse_Error then
                  return;
               end if;
            elsif not Options_Ended and then Argument = "--no-encoding" then
               Config.Input_Encoding := Posix_Tools.Commands.Rg.Input.Automatic_Encoding;
            elsif not Options_Ended and then Argument'Length >= 11
              and then Argument (Argument'First .. Argument'First + 10) = "--encoding="
            then
               Set_Encoding (Argument (Argument'First + 11 .. Argument'Last));
               if Outcome = Parse_Error then
                  return;
               end if;
            elsif not Options_Ended and then Argument'Length > 2
              and then Argument (Argument'First .. Argument'First + 1) = "-E"
            then
               Set_Encoding (Argument (Argument'First + 2 .. Argument'Last));
               if Outcome = Parse_Error then
                  return;
               end if;
            elsif not Options_Ended and then Argument = "--color" then
               if Index = Argument_Count then
                  Fail ("option requires an argument: --color");
                  return;
               end if;
               Advance_Value (Argument);
               Set_Color (Arguments.Element (Index));
               if Outcome = Parse_Error then
                  return;
               end if;
            elsif not Options_Ended and then Argument'Length >= 8
              and then Argument (Argument'First .. Argument'First + 7) = "--color="
            then
               Set_Color (Argument (Argument'First + 8 .. Argument'Last));
               if Outcome = Parse_Error then
                  return;
               end if;
            elsif not Options_Ended and then Argument = "--colors" then
               if Index = Argument_Count then
                  Fail ("option requires an argument: --colors");
                  return;
               end if;
               Advance_Value (Argument);
               Add_Color_Rule (Arguments.Element (Index));
               if Outcome = Parse_Error then
                  return;
               end if;
            elsif not Options_Ended and then Argument'Length >= 9
              and then Argument (Argument'First .. Argument'First + 8) = "--colors="
            then
               Add_Color_Rule (Argument (Argument'First + 9 .. Argument'Last));
               if Outcome = Parse_Error then
                  return;
               end if;
            elsif not Options_Ended
              and then (Argument = "--sort" or else Argument = "--sortr")
            then
               if Index = Argument_Count then
                  Fail ("option requires an argument: " & Argument);
                  return;
               end if;
               Advance_Value (Argument);
               Set_Sort
                 (Arguments.Element (Index), Descending => Argument = "--sortr");
               if Outcome = Parse_Error then
                  return;
               end if;
            elsif not Options_Ended and then Argument'Length >= 7
              and then Argument (Argument'First .. Argument'First + 6) = "--sort="
            then
               Set_Sort
                 (Argument (Argument'First + 7 .. Argument'Last), Descending => False);
               if Outcome = Parse_Error then
                  return;
               end if;
            elsif not Options_Ended and then Argument'Length >= 8
              and then Argument (Argument'First .. Argument'First + 7) = "--sortr="
            then
               Set_Sort
                 (Argument (Argument'First + 8 .. Argument'Last), Descending => True);
               if Outcome = Parse_Error then
                  return;
               end if;
            elsif not Options_Ended and then Argument = "--type-list" then
               Config.List_Types := True;
               Config.List_Files := False;
            elsif not Options_Ended and then Argument = "--type-add" then
               if Index = Argument_Count then
                  Fail ("option requires an argument: --type-add");
                  return;
               end if;
               Advance_Value (Argument);
               Add_Type (Arguments.Element (Index));
               if Outcome = Parse_Error then
                  return;
               end if;
            elsif not Options_Ended and then Argument'Length >= 11
              and then Argument (Argument'First .. Argument'First + 10) = "--type-add="
            then
               Add_Type (Argument (Argument'First + 11 .. Argument'Last));
               if Outcome = Parse_Error then
                  return;
               end if;
            elsif not Options_Ended and then Argument = "--type-clear" then
               if Index = Argument_Count then
                  Fail ("option requires an argument: --type-clear");
                  return;
               end if;
               Advance_Value (Argument);
               Clear_Type (Arguments.Element (Index));
               if Outcome = Parse_Error then
                  return;
               end if;
            elsif not Options_Ended and then Argument'Length >= 13
              and then Argument (Argument'First .. Argument'First + 12) = "--type-clear="
            then
               Clear_Type (Argument (Argument'First + 13 .. Argument'Last));
               if Outcome = Parse_Error then
                  return;
               end if;
            elsif not Options_Ended and then Argument = "--type" then
               if Index = Argument_Count then
                  Fail ("option requires an argument: --type");
                  return;
               end if;
               Advance_Value (Argument);
               Take_Type (Arguments.Element (Index), Include => True);
               if Outcome = Parse_Error then
                  return;
               end if;
            elsif not Options_Ended and then Argument'Length >= 7
              and then Argument (Argument'First .. Argument'First + 6) = "--type="
            then
               Take_Type (Argument (Argument'First + 7 .. Argument'Last), Include => True);
               if Outcome = Parse_Error then
                  return;
               end if;
            elsif not Options_Ended and then Argument = "--type-not" then
               if Index = Argument_Count then
                  Fail ("option requires an argument: --type-not");
                  return;
               end if;
               Advance_Value (Argument);
               Take_Type (Arguments.Element (Index), Include => False);
               if Outcome = Parse_Error then
                  return;
               end if;
            elsif not Options_Ended and then Argument'Length >= 11
              and then Argument (Argument'First .. Argument'First + 10) = "--type-not="
            then
               Take_Type (Argument (Argument'First + 11 .. Argument'Last), Include => False);
               if Outcome = Parse_Error then
                  return;
               end if;
            elsif not Options_Ended and then Argument = "--file" then
               if Index = Argument_Count then
                  Fail ("option requires an argument: --file");
                  return;
               end if;
               Advance_Value (Argument);
               Take_Pattern_File (Arguments.Element (Index));
            elsif not Options_Ended and then Argument'Length >= 7
              and then Argument (Argument'First .. Argument'First + 6) = "--file="
            then
               Take_Pattern_File (Argument (Argument'First + 7 .. Argument'Last));
            elsif not Options_Ended and then Argument = "--regexp" then
               if Index = Argument_Count then
                  Fail ("option requires an argument: --regexp");
                  return;
               end if;
               Advance_Value (Argument);
               Take_Pattern (Arguments.Element (Index));
            elsif not Options_Ended and then Argument'Length >= 9
              and then Argument (Argument'First .. Argument'First + 8) = "--regexp="
            then
               Take_Pattern (Argument (Argument'First + 9 .. Argument'Last));
            elsif not Options_Ended and then Argument = "--glob" then
               if Index = Argument_Count then
                  Fail ("option requires an argument: --glob");
                  return;
               end if;
               Advance_Value (Argument);
               Config.Glob_Texts.Append (Arguments.Element (Index));
            elsif not Options_Ended and then Argument'Length >= 7
              and then Argument (Argument'First .. Argument'First + 6) = "--glob="
            then
               Config.Glob_Texts.Append (Argument (Argument'First + 7 .. Argument'Last));
            elsif not Options_Ended and then Argument = "--iglob" then
               if Index = Argument_Count then
                  Fail ("option requires an argument: --iglob");
                  return;
               end if;
               Advance_Value (Argument);
               Config.Glob_Texts.Append (ASCII.SOH & Arguments.Element (Index));
            elsif not Options_Ended and then Argument'Length >= 8
              and then Argument (Argument'First .. Argument'First + 7) = "--iglob="
            then
               Config.Glob_Texts.Append (ASCII.SOH & Argument (Argument'First + 8 .. Argument'Last));
            elsif not Options_Ended and then Argument = "--glob-case-insensitive" then
               Config.All_Globs_Case_Insensitive := True;
            elsif not Options_Ended and then Argument = "--no-glob-case-insensitive" then
               Config.All_Globs_Case_Insensitive := False;
            elsif not Options_Ended and then Argument = "--ignore-case" then
               Config.Case_Mode := Insensitive_Case;
            elsif not Options_Ended and then Argument = "--case-sensitive" then
               Config.Case_Mode := Sensitive_Case;
            elsif not Options_Ended and then Argument = "--smart-case" then
               Config.Case_Mode := Smart_Case;
            elsif not Options_Ended and then Argument = "--word-regexp" then
               Config.Word := True;
            elsif not Options_Ended and then Argument = "--line-regexp" then
               Config.Line := True;
            elsif not Options_Ended and then Argument = "--hidden" then
               Config.Hidden := True;
            elsif not Options_Ended and then Argument = "--no-hidden" then
               Config.Hidden := False;
            elsif not Options_Ended and then Argument = "--follow" then
               Config.Follow := True;
            elsif not Options_Ended and then Argument = "--no-follow" then
               Config.Follow := False;
            elsif not Options_Ended and then Argument = "--one-file-system" then
               Config.Single_Device := True;
            elsif not Options_Ended and then Argument = "--no-one-file-system" then
               Config.Single_Device := False;
            elsif not Options_Ended and then Argument = "--text" then
               Config.Binary_Mode := Posix_Tools.Commands.Rg.Search.Treat_As_Text;
            elsif not Options_Ended and then Argument = "--no-text" then
               Config.Binary_Mode := Posix_Tools.Commands.Rg.Search.Detect_Binary;
            elsif not Options_Ended and then Argument = "--binary" then
               Config.Binary_Mode := Posix_Tools.Commands.Rg.Search.Search_Binary;
            elsif not Options_Ended and then Argument = "--no-binary" then
               Config.Binary_Mode := Posix_Tools.Commands.Rg.Search.Detect_Binary;
            elsif not Options_Ended and then Argument = "--null" then
               Config.Nul_Paths := True;
            elsif not Options_Ended and then Argument = "--print0" then
               Config.Nul_Paths := True;
            elsif not Options_Ended and then Argument = "--no-null" then
               Config.Nul_Paths := False;
            elsif not Options_Ended and then Argument = "--null-data" then
               Config.Nul_Records := True;
            elsif not Options_Ended and then Argument = "--no-null-data" then
               Config.Nul_Records := False;
            elsif not Options_Ended and then Argument = "--multiline" then
               Config.Multi_Record := True;
               Config.Stop_Nonmatch := False;
            elsif not Options_Ended and then Argument = "--no-multiline" then
               Config.Multi_Record := False;
            elsif not Options_Ended and then Argument = "--multiline-dotall" then
               Config.Dotall := True;
            elsif not Options_Ended and then Argument = "--no-multiline-dotall" then
               Config.Dotall := False;
            elsif not Options_Ended and then Argument = "--replace" then
               if Index = Argument_Count then
                  Fail ("option requires an argument: --replace");
                  return;
               end if;
               Advance_Value (Argument);
               Config.Replace_Set := True;
               Config.Replace_Text := To_Unbounded_String (Arguments.Element (Index));
            elsif not Options_Ended and then Argument'Length >= 10
              and then Argument (Argument'First .. Argument'First + 9) = "--replace="
            then
               Config.Replace_Set := True;
               Config.Replace_Text :=
                 To_Unbounded_String (Argument (Argument'First + 10 .. Argument'Last));
            elsif not Options_Ended and then Argument = "--no-ignore" then
               Config.Ignore_Files := False;
            elsif not Options_Ended and then Argument = "--ignore" then
               Config.Ignore_Files := True;
            elsif not Options_Ended and then Argument = "--no-ignore-vcs" then
               Config.Vcs_Ignore := False;
               Config.Global_Ignore := False;
            elsif not Options_Ended and then Argument = "--ignore-vcs" then
               Config.Vcs_Ignore := True;
               Config.Global_Ignore := True;
            elsif not Options_Ended and then Argument = "--no-ignore-dot" then
               Config.Dot_Ignore := False;
            elsif not Options_Ended and then Argument = "--ignore-dot" then
               Config.Dot_Ignore := True;
            elsif not Options_Ended and then Argument = "--no-ignore-parent" then
               Config.Parent_Ignore := False;
            elsif not Options_Ended and then Argument = "--ignore-parent" then
               Config.Parent_Ignore := True;
            elsif not Options_Ended and then Argument = "--ignore-file" then
               if Index = Argument_Count then
                  Fail ("option requires an argument: --ignore-file");
                  return;
               end if;
               Advance_Value (Argument);
               Config.Explicit_Ignore_Files.Append (Arguments.Element (Index));
            elsif not Options_Ended and then Argument'Length >= 14
              and then Argument (Argument'First .. Argument'First + 13) = "--ignore-file="
            then
               Config.Explicit_Ignore_Files.Append
                 (Argument (Argument'First + 14 .. Argument'Last));
            elsif not Options_Ended and then Argument = "--no-ignore-files" then
               Config.Explicit_Ignore_Enabled := False;
            elsif not Options_Ended and then Argument = "--ignore-files" then
               Config.Explicit_Ignore_Enabled := True;
            elsif not Options_Ended and then Argument = "--ignore-file-case-insensitive" then
               Config.Ignore_Case_Insensitive := True;
            elsif not Options_Ended and then Argument = "--no-ignore-file-case-insensitive" then
               Config.Ignore_Case_Insensitive := False;
            elsif not Options_Ended and then Argument = "--unrestricted" then
               Increase_Unrestricted;
            elsif not Options_Ended and then Argument = "--max-depth" then
               if Index = Argument_Count then
                  Fail ("option requires an argument: --max-depth");
                  return;
               end if;
               Advance_Value (Argument);
               Set_Max_Depth (Arguments.Element (Index));
               if Outcome = Parse_Error then
                  return;
               end if;
            elsif not Options_Ended and then Argument = "--maxdepth" then
               if Index = Argument_Count then
                  Fail ("option requires an argument: --maxdepth");
                  return;
               end if;
               Advance_Value (Argument);
               Set_Max_Depth (Arguments.Element (Index));
               if Outcome = Parse_Error then
                  return;
               end if;
            elsif not Options_Ended and then Argument'Length > 12
              and then Argument (Argument'First .. Argument'First + 11) = "--max-depth="
            then
               Set_Max_Depth (Argument (Argument'First + 12 .. Argument'Last));
               if Outcome = Parse_Error then
                  return;
               end if;
            elsif not Options_Ended and then Argument = "--max-filesize" then
               if Index = Argument_Count then
                  Fail ("option requires an argument: --max-filesize");
                  return;
               end if;
               Advance_Value (Argument);
               Set_Max_File_Size (Arguments.Element (Index));
               if Outcome = Parse_Error then
                  return;
               end if;
            elsif not Options_Ended and then Argument = "--max-filesize=" then
               Set_Max_File_Size ("");
               return;
            elsif not Options_Ended and then Argument'Length > 15
              and then Argument (Argument'First .. Argument'First + 14) = "--max-filesize="
            then
               Set_Max_File_Size (Argument (Argument'First + 15 .. Argument'Last));
               if Outcome = Parse_Error then
                  return;
               end if;
            elsif not Options_Ended and then Argument = "--line-number" then
               Config.Line_Numbers := Enabled;
            elsif not Options_Ended and then Argument = "--no-line-number" then
               Config.Line_Numbers := Disabled;
            elsif not Options_Ended and then Argument = "--with-filename" then
               Config.File_Names := Enabled;
            elsif not Options_Ended and then Argument = "--no-filename" then
               Config.File_Names := Disabled;
            elsif not Options_Ended and then Argument = "--column" then
               Config.Column_Number := True;
            elsif not Options_Ended and then Argument = "--no-column" then
               Config.Column_Number := False;
            elsif not Options_Ended and then Argument = "--heading" then
               Config.Heading_Mode := Enabled;
            elsif not Options_Ended and then Argument = "--no-heading" then
               Config.Heading_Mode := Disabled;
            elsif not Options_Ended and then Argument = "--invert-match" then
               Config.Inverted := True;
            elsif not Options_Ended and then Argument = "--no-invert-match" then
               Config.Inverted := False;
            elsif not Options_Ended and then Argument = "--quiet" then
               Config.Quiet_Requested := True;
            elsif not Options_Ended and then Argument = "--count" then
               Config.Result_Format := Posix_Tools.Commands.Rg.Rendering.Count_Lines;
            elsif not Options_Ended and then Argument = "--count-matches" then
               Config.Result_Format := Posix_Tools.Commands.Rg.Rendering.Count_Matches;
            elsif not Options_Ended and then Argument = "--only-matching" then
               Config.Match_Only := True;
            elsif not Options_Ended and then Argument = "--files-with-matches" then
               Config.Result_Format := Posix_Tools.Commands.Rg.Rendering.Files_With_Matches;
            elsif not Options_Ended and then Argument = "--files-without-match" then
               Config.Result_Format := Posix_Tools.Commands.Rg.Rendering.Files_Without_Match;
            elsif not Options_Ended and then Argument = "--max-count" then
               if Index = Argument_Count then
                  Fail ("option requires an argument: --max-count");
                  return;
               end if;
               Advance_Value (Argument);
               Set_Max_Count (Arguments.Element (Index));
               if Outcome = Parse_Error then
                  return;
               end if;
            elsif not Options_Ended and then Argument = "--after-context" then
               if Index = Argument_Count then
                  Fail ("option requires an argument: --after-context");
                  return;
               end if;
               Advance_Value (Argument);
               Set_Context_Count
                 (Arguments.Element (Index),
                  "--after-context",
                  Before   => False,
                  After    => True,
                  Specific => True);
               if Outcome = Parse_Error then
                  return;
               end if;
            elsif not Options_Ended and then Argument'Length >= 16
              and then Argument (Argument'First .. Argument'First + 15) = "--after-context="
            then
               Set_Context_Count
                 (Argument (Argument'First + 16 .. Argument'Last),
                  "--after-context",
                  Before => False,
                  After  => True,
                  Specific => True);
               if Outcome = Parse_Error then
                  return;
               end if;
            elsif not Options_Ended and then Argument = "--before-context" then
               if Index = Argument_Count then
                  Fail ("option requires an argument: --before-context");
                  return;
               end if;
               Advance_Value (Argument);
               Set_Context_Count
                 (Arguments.Element (Index),
                  "--before-context",
                  Before   => True,
                  After    => False,
                  Specific => True);
               if Outcome = Parse_Error then
                  return;
               end if;
            elsif not Options_Ended and then Argument'Length >= 17
              and then Argument (Argument'First .. Argument'First + 16) = "--before-context="
            then
               Set_Context_Count
                 (Argument (Argument'First + 17 .. Argument'Last),
                  "--before-context",
                  Before => True,
                  After  => False,
                  Specific => True);
               if Outcome = Parse_Error then
                  return;
               end if;
            elsif not Options_Ended and then Argument = "--context" then
               if Index = Argument_Count then
                  Fail ("option requires an argument: --context");
                  return;
               end if;
               Advance_Value (Argument);
               Set_Context_Count
                 (Arguments.Element (Index),
                  "--context",
                  Before   => True,
                  After    => True,
                  Specific => False);
               if Outcome = Parse_Error then
                  return;
               end if;
            elsif not Options_Ended and then Argument'Length >= 10
              and then Argument (Argument'First .. Argument'First + 9) = "--context="
            then
               Set_Context_Count
                 (Argument (Argument'First + 10 .. Argument'Last),
                  "--context",
                  Before => True,
                  After  => True,
                  Specific => False);
               if Outcome = Parse_Error then
                  return;
               end if;
            elsif not Options_Ended and then Argument = "--context-separator" then
               if Index = Argument_Count then
                  Fail ("option requires an argument: --context-separator");
                  return;
               end if;
               Advance_Value (Argument);
               Config.Separator := To_Unbounded_String (Arguments.Element (Index));
            elsif not Options_Ended and then Argument'Length >= 20
              and then Argument (Argument'First .. Argument'First + 19) = "--context-separator="
            then
               Config.Separator :=
                 To_Unbounded_String (Argument (Argument'First + 20 .. Argument'Last));
            elsif not Options_Ended and then Argument = "--no-context-separator" then
               Config.Separator := Null_Unbounded_String;
            elsif not Options_Ended and then Argument'Length > 12
              and then Argument (Argument'First .. Argument'First + 11) = "--max-count="
            then
               Set_Max_Count (Argument (Argument'First + 12 .. Argument'Last));
               if Outcome = Parse_Error then
                  return;
               end if;
            elsif not Options_Ended and then Argument'Length > 2
              and then Argument (Argument'First .. Argument'First + 1) = "--"
            then
               Fail ("unknown option: " & Argument);
               return;
            elsif not Options_Ended and then Argument'Length > 1
              and then Argument (Argument'First) = '-'
            then
               declare
                  Position : Positive := Argument'First + 1;
               begin
                  while Position <= Argument'Last loop
                     case Argument (Position) is
                        when 'F' =>
                           Config.Fixed := True;
                        when 'i' =>
                           Config.Case_Mode := Insensitive_Case;
                        when 's' =>
                           Config.Case_Mode := Sensitive_Case;
                        when 'S' =>
                           Config.Case_Mode := Smart_Case;
                        when 'w' =>
                           Config.Word := True;
                        when 'x' =>
                           Config.Line := True;
                        when 'n' =>
                           Config.Line_Numbers := Enabled;
                        when 'N' =>
                           Config.Line_Numbers := Disabled;
                        when 'H' =>
                           Config.File_Names := Enabled;
                        when 'I' =>
                           Config.File_Names := Disabled;
                        when 'L' =>
                           Config.Follow := True;
                        when 'U' =>
                           Config.Multi_Record := True;
                           Config.Stop_Nonmatch := False;
                        when 'v' =>
                           Config.Inverted := True;
                        when 'a' =>
                           Config.Binary_Mode := Posix_Tools.Commands.Rg.Search.Treat_As_Text;
                        when '0' =>
                           Config.Nul_Paths := True;
                        when 'u' =>
                           Increase_Unrestricted;
                        when 'q' =>
                           Config.Quiet_Requested := True;
                        when 'c' =>
                           Config.Result_Format := Posix_Tools.Commands.Rg.Rendering.Count_Lines;
                        when 'l' =>
                           Config.Result_Format := Posix_Tools.Commands.Rg.Rendering.Files_With_Matches;
                        when 'o' =>
                           Config.Match_Only := True;
                        when 'r' =>
                           if Position < Argument'Last then
                              Config.Replace_Text :=
                                To_Unbounded_String (Argument (Position + 1 .. Argument'Last));
                           elsif Index < Argument_Count then
                              Advance_Value ("-" & Argument (Position));
                              Config.Replace_Text := To_Unbounded_String (Arguments.Element (Index));
                           else
                              Fail ("option requires an argument: -r");
                              return;
                           end if;
                           Config.Replace_Set := True;
                           exit;
                        when 'j' =>
                           if Position < Argument'Last then
                              Set_Threads (Argument (Position + 1 .. Argument'Last));
                           elsif Index < Argument_Count then
                              Advance_Value ("-" & Argument (Position));
                              Set_Threads (Arguments.Element (Index));
                           else
                              Fail ("option requires an argument: -j");
                           end if;
                           if Outcome = Parse_Error then
                              return;
                           end if;
                           exit;
                        when 'g' =>
                           if Position < Argument'Last then
                              Config.Glob_Texts.Append (Argument (Position + 1 .. Argument'Last));
                           elsif Index < Argument_Count then
                              Advance_Value ("-" & Argument (Position));
                              Config.Glob_Texts.Append (Arguments.Element (Index));
                           else
                              Fail ("option requires an argument: -g");
                              return;
                           end if;
                           exit;
                        when 't' | 'T' =>
                           declare
                              Include : constant Boolean := Argument (Position) = 't';
                           begin
                              if Position < Argument'Last then
                                 Take_Type
                                   (Argument (Position + 1 .. Argument'Last), Include);
                              elsif Index < Argument_Count then
                                 Advance_Value ("-" & Argument (Position));
                                 Take_Type (Arguments.Element (Index), Include);
                              else
                                 Fail
                                   ("option requires an argument: -" & Argument (Position));
                              end if;
                           end;
                           if Outcome = Parse_Error then
                              return;
                           end if;
                           exit;
                        when 'm' =>
                           if Position < Argument'Last then
                              Set_Max_Count (Argument (Position + 1 .. Argument'Last));
                           elsif Index < Argument_Count then
                              Advance_Value ("-" & Argument (Position));
                              Set_Max_Count (Arguments.Element (Index));
                           else
                              Fail ("option requires an argument: -m");
                           end if;
                           if Outcome = Parse_Error then
                              return;
                           end if;
                           exit;
                        when 'A' | 'B' | 'C' =>
                           declare
                              Option : constant Character := Argument (Position);
                              Value  : Unbounded_String;
                           begin
                              if Position < Argument'Last then
                                 Value := To_Unbounded_String
                                   (Argument (Position + 1 .. Argument'Last));
                              elsif Index < Argument_Count then
                                 Advance_Value ("-" & Argument (Position));
                                 Value := To_Unbounded_String (Arguments.Element (Index));
                              else
                                 Fail ("option requires an argument: -" & Option);
                                 return;
                              end if;
                              Set_Context_Count
                                (To_String (Value),
                                 "-" & Option,
                                 Before => Option in 'B' | 'C',
                                 After  => Option in 'A' | 'C',
                                 Specific => Option /= 'C');
                           end;
                           if Outcome = Parse_Error then
                              return;
                           end if;
                           exit;
                        when 'e' =>
                           if Position < Argument'Last then
                              Take_Pattern (Argument (Position + 1 .. Argument'Last));
                           elsif Index < Argument_Count then
                              Advance_Value ("-" & Argument (Position));
                              Take_Pattern (Arguments.Element (Index));
                           else
                              Fail ("option requires an argument: -e");
                              return;
                           end if;
                           exit;
                        when 'f' =>
                           if Position < Argument'Last then
                              Take_Pattern_File (Argument (Position + 1 .. Argument'Last));
                           elsif Index < Argument_Count then
                              Advance_Value ("-" & Argument (Position));
                              Take_Pattern_File (Arguments.Element (Index));
                           else
                              Fail ("option requires an argument: -f");
                              return;
                           end if;
                           exit;
                        when others =>
                           Fail ("unknown option: -" & Argument (Position));
                           return;
                     end case;
                     Position := Position + 1;
                  end loop;
               end;
            else
               Operands.Append (Argument);
            end if;
         end;
         Index := Index + 1;
      end loop;

      if Config.List_Types then
         null;
      elsif Config.List_Files then
         if Config.Fixed
           or else Config.Word
           or else Config.Line
           or else Config.Line_Numbers /= Automatic
           or else Config.File_Names /= Automatic
           or else Config.Column_Number
           or else Config.Inverted
           or else Config.Match_Limit /= Natural'Last
           or else Config.Before_Lines /= 0
           or else Config.After_Lines /= 0
           or else Config.Result_Format /= Posix_Tools.Commands.Rg.Rendering.Matching_Lines
           or else Config.Quiet_Requested
           or else Config.Match_Only
           or else Config.Replace_Set
         then
            Fail ("--files cannot be combined with search or result options");
            return;
         end if;
         Config.Paths := Operands;
      elsif Has_Explicit_Pattern then
         Config.Paths := Operands;
      elsif Operands.Is_Empty then
         Fail ("a pattern is required");
         return;
      else
         Take_Pattern (Operands.First_Element);
         for Position in Operands.First_Index + 1 .. Operands.Last_Index loop
            Config.Paths.Append (Operands.Element (Position));
         end loop;
      end if;

      if not Config.List_Files and then not Config.List_Types then
         for Source of Config.Pattern_Sources loop
            if Source (Source'First) = File_Pattern
              and then Source (Source'First + 1 .. Source'Last) = "-"
            then
               Config.Used_Pattern_Stdin := True;
            end if;
         end loop;

         if Config.Used_Pattern_Stdin then
            for Search_Path of Config.Paths loop
               if Search_Path = "-" then
                  Fail ("standard input cannot be used for both patterns and search data");
                  return;
               end if;
            end loop;
         end if;

         for Source of Config.Pattern_Sources loop
            declare
               Payload : constant String := Source (Source'First + 1 .. Source'Last);
            begin
               if Source (Source'First) = Inline_Pattern then
                  Config.Pattern_Texts.Append (Payload);
               elsif not Load_Pattern_File (Payload) then
                  return;
               end if;
            end;
         end loop;
      end if;
   end Parse;

   function Case_Handling
     (Config : Invocation) return Posix_Tools.Commands.Rg.Patterns.Case_Mode
   is
   begin
      case Config.Case_Mode is
         when Sensitive_Case =>
            return Posix_Tools.Commands.Rg.Patterns.Sensitive;
         when Insensitive_Case =>
            return Posix_Tools.Commands.Rg.Patterns.Insensitive;
         when Smart_Case =>
            for Source of Config.Pattern_Texts loop
               if Regexp.Contains_Uppercase (Source, Regexp.UTF_8_Mode) then
                  return Posix_Tools.Commands.Rg.Patterns.Sensitive;
               end if;
            end loop;
            return Posix_Tools.Commands.Rg.Patterns.Insensitive;
      end case;
   end Case_Handling;

   function Discovery_Policy
     (Config     : Invocation;
      Globs      : Posix_Tools.Commands.Rg.Globs.Policy;
      Prefix_Dot : Boolean;
      Style      : Posix_Tools.Commands.Rg.Rendering.Format)
      return Posix_Tools.Commands.Rg.Traversal.Discovery_Options is
   begin
      return
        (Include_Hidden => Include_Hidden (Config),
         Use_Ignore     => Use_Ignore_Files (Config),
         Use_Vcs_Ignore => Use_Vcs_Ignore (Config),
         Use_Global_Ignore => Use_Global_Ignore (Config),
         Use_Repository_Exclude =>
           Use_Repository_Exclude (Config),
         Require_Git       => Require_Git (Config),
         Use_Dot_Ignore => Use_Dot_Ignore (Config),
         Use_Parent_Ignore => Use_Parent_Ignore (Config),
         Ignore_Files => Ignore_File_List (Config),
         Ignore_Case_Insensitive =>
           Ignore_Files_Case_Insensitive (Config),
         Follow_Links   => Follow_Links (Config),
         One_File_System => One_File_System (Config),
         Max_Depth      => Max_Depth (Config),
         Max_File_Size  => Max_File_Size (Config),
         Prefix_Dot     => Prefix_Dot,
         Null_Pathnames => Null_Pathnames (Config),
         Sort           => Sort_Order (Config),
         Glob_Policy    => Globs,
         Type_Policy    => Type_Filter (Config),
         Style          => Style,
         Diagnostics    => Diagnostics (Config),
         Messages       => Messages (Config),
         Ignore_Messages => Ignore_Messages (Config));
   end Discovery_Policy;

   function Diagnostic (Config : Invocation) return String is
   begin
      return (if Config.Error_Text.Is_Empty then "" else Config.Error_Text.First_Element);
   end Diagnostic;

   function Generation (Config : Invocation) return Generation_Kind is
     (Config.Generate);

   function Columns (Config : Invocation) return Boolean is
   begin
      return Config.Column_Number;
   end Columns;

   function Byte_Offsets (Config : Invocation) return Boolean is
     (Config.Byte_Offset);

   function Include_Zero_Counts (Config : Invocation) return Boolean is
     (Config.Include_Zero);

   function Pass_Through (Config : Invocation) return Boolean is
     (Result_Policy (Config).Pass_Through);

   function CRLF (Config : Invocation) return Boolean is
     (Config.Crlf_Mode);

   function Stop_On_Nonmatch (Config : Invocation) return Boolean is
     (Config.Stop_Nonmatch and then not Config.Inverted);

   function Allow_Mmap (Config : Invocation) return Boolean is
     (Config.Mmap_Allowed);

   function Use_Dot_Ignore (Config : Invocation) return Boolean is
     (Config.Dot_Ignore);

   function Character_Mode (Config : Invocation) return Regexp.Character_Mode_Type is
     (if Config.Unicode then Regexp.UTF_8_Mode else Regexp.ASCII_Mode);

   function Trim_Output (Config : Invocation) return Boolean is
     (Config.Trim_Lines);

   function Match_Field_Separator (Config : Invocation) return String is
     (To_String (Config.Match_Separator));

   function Context_Field_Separator (Config : Invocation) return String is
     (To_String (Config.Context_Field_Separator));

   function Rewrite_Path_Separator (Config : Invocation) return Boolean is
     (Config.Path_Separator_Set);

   function Path_Separator (Config : Invocation) return Character is
     (Config.Output_Path_Separator);

   function Max_Columns (Config : Invocation) return Natural is
     (Config.Column_Limit);

   function Max_Columns_Preview (Config : Invocation) return Boolean is
     (Config.Column_Preview);

   function Binary_Handling
     (Config : Invocation) return Posix_Tools.Commands.Rg.Search.Binary_Policy is
   begin
      return Config.Binary_Mode;
   end Binary_Handling;

   function After_Context (Config : Invocation) return Natural is
   begin
      return Config.After_Lines;
   end After_Context;

   function Before_Context (Config : Invocation) return Natural is
   begin
      return Config.Before_Lines;
   end Before_Context;

   function Context_Separator (Config : Invocation) return String is
   begin
      return To_String (Config.Separator);
   end Context_Separator;

   function Fixed_Strings (Config : Invocation) return Boolean is
   begin
      return Config.Fixed;
   end Fixed_Strings;

   function Files_Only (Config : Invocation) return Boolean is
   begin
      return Config.List_Files;
   end Files_Only;

   function Type_Filter
     (Config : Invocation) return Posix_Tools.Commands.Rg.Types.Policy is
   begin
      return Config.File_Types;
   end Type_Filter;

   function Type_List_Only (Config : Invocation) return Boolean is
   begin
      return Config.List_Types;
   end Type_List_Only;

   function Include_Hidden (Config : Invocation) return Boolean is
   begin
      return Config.Hidden;
   end Include_Hidden;

   function Headings
     (Config             : Invocation;
      Output_Is_Terminal : Boolean) return Boolean
   is
   begin
      return
        Config.Heading_Mode = Enabled
        or else (Config.Heading_Mode = Automatic and then Output_Is_Terminal);
   end Headings;

   function Glob (Config : Invocation; Index : Positive) return String is
      Value : constant String := Config.Glob_Texts.Element (Index);
   begin
      return
        (if Value'Length > 0 and then Value (Value'First) = ASCII.SOH
         then Value (Value'First + 1 .. Value'Last)
         else Value);
   end Glob;

   function Glob_Case_Insensitive (Config : Invocation; Index : Positive) return Boolean is
      Value : constant String := Config.Glob_Texts.Element (Index);
   begin
      return Config.All_Globs_Case_Insensitive
        or else (Value'Length > 0 and then Value (Value'First) = ASCII.SOH);
   end Glob_Case_Insensitive;

   function Glob_Count (Config : Invocation) return Natural is
   begin
      return Natural (Config.Glob_Texts.Length);
   end Glob_Count;

   function Has_Preprocessor (Config : Invocation) return Boolean is
     (Length (Config.Pre_Command) > 0);

   function Preprocessor (Config : Invocation) return String is
     (To_String (Config.Pre_Command));

   function Pre_Glob_Count (Config : Invocation) return Natural is
     (Natural (Config.Pre_Glob_Texts.Length));

   function Pre_Glob (Config : Invocation; Index : Positive) return String is
     (Config.Pre_Glob_Texts.Element (Index));

   function Search_Zip (Config : Invocation) return Boolean is
     (Config.Search_Compressed);

   function Follow_Links (Config : Invocation) return Boolean is
   begin
      return Config.Follow;
   end Follow_Links;

   function Invert_Match (Config : Invocation) return Boolean is
   begin
      return Config.Inverted;
   end Invert_Match;

   function Max_Depth (Config : Invocation) return Natural is
   begin
      return Config.Depth_Limit;
   end Max_Depth;

   function Max_File_Size (Config : Invocation) return Long_Long_Integer is
   begin
      return Config.File_Size_Limit;
   end Max_File_Size;

   function Sort_Order
     (Config : Invocation) return Posix_Tools.Commands.Rg.Traversal.Sort_Order is
   begin
      return Config.Ordering;
   end Sort_Order;

   function Threads (Config : Invocation) return Natural is
   begin
      return
        (if Config.Line_Buffered or else Has_Preprocessor (Config) or else Config.Search_Compressed
         then 1
         else Config.Worker_Count);
   end Threads;

   function One_File_System (Config : Invocation) return Boolean is
   begin
      return Config.Single_Device;
   end One_File_System;

   function Null_Data (Config : Invocation) return Boolean is
   begin
      return Config.Nul_Records;
   end Null_Data;

   function Null_Pathnames (Config : Invocation) return Boolean is
   begin
      return Config.Nul_Paths;
   end Null_Pathnames;

   function Multiline (Config : Invocation) return Boolean is
   begin
      return Config.Multi_Record;
   end Multiline;

   function Multiline_Dotall (Config : Invocation) return Boolean is
   begin
      return Config.Dotall;
   end Multiline_Dotall;

   function Has_Replacement (Config : Invocation) return Boolean is
   begin
      return Config.Replace_Set;
   end Has_Replacement;

   function Replacement (Config : Invocation) return String is
   begin
      return To_String (Config.Replace_Text);
   end Replacement;

   function Statistics (Config : Invocation) return Boolean is
   begin
      return Config.Show_Statistics;
   end Statistics;

   function Json_Output (Config : Invocation) return Boolean is
   begin
      return Config.Json;
   end Json_Output;

   function Diagnostics
     (Config : Invocation) return Posix_Tools.Commands.Rg.Diagnostics.Log_Level is
   begin
      return Config.Logging;
   end Diagnostics;

   function Messages (Config : Invocation) return Boolean is
   begin
      return Config.Show_Messages;
   end Messages;

   function Ignore_Messages (Config : Invocation) return Boolean is
   begin
      return Config.Show_Ignore_Messages;
   end Ignore_Messages;

   function Encoding
     (Config : Invocation) return Posix_Tools.Commands.Rg.Input.Encoding_Mode is
   begin
      return Config.Input_Encoding;
   end Encoding;

   function Color_Handling
     (Config : Invocation) return Posix_Tools.Commands.Rg.Rendering.Color_Mode is
   begin
      return Config.Color_Output;
   end Color_Handling;

   function Color_Palette
     (Config : Invocation) return Posix_Tools.Commands.Rg.Colors.Palette is
   begin
      return Config.Colors;
   end Color_Palette;

   function Hyperlink_Format (Config : Invocation) return String is
     (To_String (Config.Hyperlink));

   function Has_Hostname_Command (Config : Invocation) return Boolean is
     (Length (Config.Hostname_Program) > 0);

   function Hostname_Command (Config : Invocation) return String is
     (To_String (Config.Hostname_Program));

   function Max_Count (Config : Invocation) return Natural is
   begin
      return Config.Match_Limit;
   end Max_Count;

   function Result_Policy (Config : Invocation) return Posix_Tools.Commands.Rg.Search.Result_Plan is
      Selected_Mode : Posix_Tools.Commands.Rg.Rendering.Result_Mode := Config.Result_Format;
   begin
      if Config.Inverted then
         if Selected_Mode = Posix_Tools.Commands.Rg.Rendering.Count_Matches then
            Selected_Mode := Posix_Tools.Commands.Rg.Rendering.Count_Lines;
         end if;
      elsif Config.Match_Only then
         if Selected_Mode = Posix_Tools.Commands.Rg.Rendering.Matching_Lines then
            Selected_Mode := Posix_Tools.Commands.Rg.Rendering.Only_Matching;
         elsif Selected_Mode = Posix_Tools.Commands.Rg.Rendering.Count_Lines then
            Selected_Mode := Posix_Tools.Commands.Rg.Rendering.Count_Matches;
         end if;
      end if;
      if Config.Quiet_Requested and then Selected_Mode /= Posix_Tools.Commands.Rg.Rendering.Files_Without_Match then
         Selected_Mode := Posix_Tools.Commands.Rg.Rendering.Quiet;
      end if;
      return
        (Mode => Selected_Mode,
         Quiet => Config.Quiet_Requested,
         Pass_Through => Config.Passthrough
           and then Selected_Mode in Posix_Tools.Commands.Rg.Rendering.Matching_Lines
             | Posix_Tools.Commands.Rg.Rendering.Only_Matching);
   end Result_Policy;

   function Mode (Config : Invocation) return Posix_Tools.Commands.Rg.Rendering.Result_Mode is
     (Result_Policy (Config).Mode);

   function Only_Matching (Config : Invocation) return Boolean is
   begin
      return Config.Match_Only;
   end Only_Matching;

   function Line_Numbers
     (Config             : Invocation;
      Output_Is_Terminal : Boolean) return Boolean
   is
   begin
      return
        Config.Line_Numbers = Enabled
        or else
          (Config.Line_Numbers = Automatic
           and then (Config.Column_Number or else Output_Is_Terminal));
   end Line_Numbers;

   function Path (Config : Invocation; Index : Positive) return String is
   begin
      return Config.Paths.Element (Index);
   end Path;

   function Path_Count (Config : Invocation) return Natural is
   begin
      return Natural (Config.Paths.Length);
   end Path_Count;

   function Pattern (Config : Invocation; Index : Positive) return String is
   begin
      return Config.Pattern_Texts.Element (Index);
   end Pattern;

   function Pattern_Count (Config : Invocation) return Natural is
   begin
      return Natural (Config.Pattern_Texts.Length);
   end Pattern_Count;

   function Pattern_Stdin_Used (Config : Invocation) return Boolean is
   begin
      return Config.Used_Pattern_Stdin;
   end Pattern_Stdin_Used;

   function Prefix_Filename
     (Config          : Invocation;
      Automatic_Value : Boolean) return Boolean
   is
   begin
      return
        Config.File_Names = Enabled
        or else (Config.File_Names = Automatic and then Automatic_Value);
   end Prefix_Filename;

   function Use_Ignore_Files (Config : Invocation) return Boolean is
   begin
      return Config.Ignore_Files;
   end Use_Ignore_Files;

   function Use_Parent_Ignore (Config : Invocation) return Boolean is
   begin
      return Config.Parent_Ignore;
   end Use_Parent_Ignore;

   function Use_Vcs_Ignore (Config : Invocation) return Boolean is
   begin
      return Config.Vcs_Ignore;
   end Use_Vcs_Ignore;

   function Use_Global_Ignore (Config : Invocation) return Boolean is
     (Config.Global_Ignore);

   function Use_Repository_Exclude (Config : Invocation) return Boolean is
     (Config.Repository_Exclude);

   function DFA_Size_Limit (Config : Invocation) return Natural is
     (Config.DFA_Bytes);

   function Regex_Size_Limit (Config : Invocation) return Natural is
     (Config.Regex_Bytes);

   function Require_Git (Config : Invocation) return Boolean is
     (Config.Git_Required);

   function Ignore_File_Count (Config : Invocation) return Natural is
     (if Config.Explicit_Ignore_Enabled
      then Natural (Config.Explicit_Ignore_Files.Length)
      else 0);

   function Ignore_File (Config : Invocation; Index : Positive) return String is
     (Config.Explicit_Ignore_Files.Element (Index));

   function Ignore_File_List (Config : Invocation) return Posix_Tools.Arguments.Vector is
     (if Config.Explicit_Ignore_Enabled
      then Config.Explicit_Ignore_Files
      else Posix_Tools.Arguments.Empty);

   function Ignore_Files_Case_Insensitive (Config : Invocation) return Boolean is
     (Config.Ignore_Case_Insensitive);

   function Whole_Line (Config : Invocation) return Boolean is
   begin
      return Config.Line;
   end Whole_Line;

   function Whole_Word (Config : Invocation) return Boolean is
   begin
      return Config.Word;
   end Whole_Word;
end Posix_Tools.Commands.Rg.Options;
