with Posix_Tools.Commands.Rg.Native_Search;
with System;
with System.Storage_Elements;

package body Posix_Tools.Commands.Rg.Patterns is
   use type Regexp.Compile_Status;
   use type Regexp.Copy_Status;
   use type Regexp.Match_Abort_Callback;
   use type Regexp.Match_Status;
   use type Regexp.Pattern_Policy_Status;

   Ripgrep_Default_Policy : constant Regexp.Pattern_Policy :=
     (Allow_Backreferences => False,
      Allow_Lookaround     => False,
      Allow_Atomic         => False,
      others               => True);

   function Compile_Source
     (Source  : String;
      Options : Compile_Options;
      Anchored : Boolean)
      return Regexp.Compile_Result;

   procedure Cache_Required_Literal (Pattern : in out Compiled_Pattern);
   procedure Cache_Required_Prefix (Pattern : in out Compiled_Pattern);
   procedure Cache_Alternative_Literals
     (Pattern : in out Compiled_Pattern;
      Source  : String);
   function Literal_Find
     (Pattern : Compiled_Pattern;
      Text    : String;
      From    : Positive := 1) return Natural;
   function Prefix_Find
     (Pattern : Compiled_Pattern;
      Text    : String;
      From    : Positive := 1) return Natural;
   function Cached_Literal_Find
     (Value  : String;
      Skip   : Literal_Skip_Table;
      Anchor : Positive;
      Text   : String;
      From   : Positive) return Natural;
   function Literal_Occurs (Pattern : Compiled_Pattern; Text : String) return Boolean;
   function Literal_Occurs
     (Pattern : Compiled_Pattern;
      Data    : Ada.Streams.Stream_Element_Array) return Boolean;
   function Alternative_Literal_Occurs
     (Pattern : Compiled_Pattern;
      Text    : String) return Boolean;
   function Alternative_Literal_Occurs
     (Pattern : Compiled_Pattern;
      Data    : Ada.Streams.Stream_Element_Array) return Boolean;
   function Compute_Chunk_Probe_Is_Exact
     (Pattern           : Compiled_Pattern;
      Record_Terminator : Character) return Boolean;

   --  Native search uses a SIMD single-byte gate before bounded multi-byte
   --  search. Keeping the small-input BMH path avoids foreign-call overhead.
   Vector_Scan_Minimum_Bytes : constant := 64;

   function Rarity (Value : Character) return Natural;

   function Rarity (Value : Character) return Natural is
   begin
      return
        (case Value is
            when ' ' | ASCII.HT | ASCII.LF | ASCII.CR => 0,
            when 'e' | 'E' => 1,
            when 't' | 'T' => 2,
            when 'a' | 'A' => 3,
            when 'o' | 'O' => 4,
            when 'i' | 'I' => 5,
            when 'n' | 'N' => 6,
            when 's' | 'S' => 7,
            when 'h' | 'H' => 8,
            when 'r' | 'R' => 9,
            when '_' => 10,
            when 'd' | 'D' => 10,
            when 'l' | 'L' => 11,
            --  Decimal digits are common in source code, generated tables and
            --  logs.  Treating every non-letter as maximally rare made the
            --  prefilter select digits over substantially rarer letters.
            when '0' .. '9' => 12,
            when 'u' | 'U' => 12,
            when 'c' | 'C' => 13,
            when 'm' | 'M' => 14,
            when 'f' | 'F' => 15,
            when 'p' | 'P' => 16,
            when 'g' | 'G' => 17,
            when 'w' | 'W' => 18,
            when 'y' | 'Y' => 19,
            when 'b' | 'B' => 20,
            when 'v' | 'V' => 21,
            when 'k' | 'K' => 22,
            when 'x' | 'X' => 23,
            when 'j' | 'J' => 24,
            when 'q' | 'Q' => 25,
            when 'z' | 'Z' => 26,
            when others => 64);
   end Rarity;

   procedure Cache_Required_Literal (Pattern : in out Compiled_Pattern) is
      use Ada.Strings.Unbounded;
      Buffer   : String (1 .. Regexp.Default_Max_Pattern_Length);
      Last     : Natural;
      Status   : Regexp.Copy_Status;
      Features : constant Regexp.Pattern_Features := Regexp.Features (Pattern.Expression);
   begin
      Pattern.Required_Literal := Null_Unbounded_String;
      Pattern.Literal_Length := 0;
      Pattern.Literal_Skip := [others => 1];
      Pattern.Literal_Anchor := 1;
      if not Pattern.Match.Case_Sensitive or else Features.Has_Scoped_Options then
         return;
      end if;
      Regexp.Required_Literal (Pattern.Expression, Buffer, Last, Status);
      if Status = Regexp.Copy_Ok and then Last > 0 then
         Pattern.Required_Literal := To_Unbounded_String (Buffer (1 .. Last));
         Pattern.Literal_Text (1 .. Last) := Buffer (1 .. Last);
         Pattern.Literal_Length := Last;
         Pattern.Literal_Skip := [others => Last];
         for Index in 1 .. Last - 1 loop
            Pattern.Literal_Skip (Buffer (Index)) := Last - Index;
         end loop;
         for Index in 2 .. Last loop
            if Rarity (Buffer (Index)) > Rarity (Buffer (Pattern.Literal_Anchor)) then
               Pattern.Literal_Anchor := Index;
            end if;
         end loop;
      end if;
   end Cache_Required_Literal;

   procedure Cache_Required_Prefix (Pattern : in out Compiled_Pattern) is
      use Ada.Strings.Unbounded;
      Buffer   : String (1 .. Regexp.Default_Max_Pattern_Length);
      Last     : Natural;
      Status   : Regexp.Copy_Status;
      Features : constant Regexp.Pattern_Features := Regexp.Features (Pattern.Expression);
   begin
      Pattern.Required_Prefix := Null_Unbounded_String;
      Pattern.Prefix_Length := 0;
      Pattern.Prefix_Skip := [others => 1];
      Pattern.Prefix_Anchor := 1;
      if not Pattern.Match.Case_Sensitive or else Features.Has_Scoped_Options then
         return;
      end if;
      Regexp.Required_Prefix (Pattern.Expression, Buffer, Last, Status);
      if Status = Regexp.Copy_Ok and then Last > 0 then
         Pattern.Required_Prefix := To_Unbounded_String (Buffer (1 .. Last));
         Pattern.Prefix_Text (1 .. Last) := Buffer (1 .. Last);
         Pattern.Prefix_Length := Last;
         Pattern.Prefix_Skip := [others => Last];
         for Index in 1 .. Last - 1 loop
            Pattern.Prefix_Skip (Buffer (Index)) := Last - Index;
         end loop;
         for Index in 2 .. Last loop
            if Rarity (Buffer (Index)) > Rarity (Buffer (Pattern.Prefix_Anchor)) then
               Pattern.Prefix_Anchor := Index;
            end if;
         end loop;
      end if;
   end Cache_Required_Prefix;

   procedure Cache_Alternative_Literals
     (Pattern : in out Compiled_Pattern;
      Source  : String)
   is
      use Ada.Strings.Unbounded;
      Candidates     : Alternative_Literal_Array;
      Anchors        : Alternative_Anchor_Array := [others => 1];
      Current        : Unbounded_String;
      Count          : Natural := 0;
      Position       : Integer := Source'First;
      Closing        : Natural := 0;
      Saw_Alternation : Boolean := False;
      Valid          : Boolean := True;
      Wrapped        : Boolean := False;
      Leading_Anchor : Boolean := False;

      procedure Finish_Branch;

      procedure Finish_Branch is
         Value : constant String := To_String (Current);
      begin
         if Value = "" or else Count = Max_Alternative_Literals then
            Valid := False;
            return;
         end if;
         Count := Count + 1;
         Candidates (Count) := Current;
         Pattern.Alternative_Texts (Count) (1 .. Value'Length) := Value;
         Pattern.Alternative_Lengths (Count) := Value'Length;
         for Index in 2 .. Value'Length loop
            if Rarity (Value (Index)) > Rarity (Value (Anchors (Count))) then
               Anchors (Count) := Index;
            end if;
         end loop;
         Current := Null_Unbounded_String;
      end Finish_Branch;
   begin
      Pattern.Alternative_Literals := [others => Null_Unbounded_String];
      Pattern.Alternative_Lengths := [others => 0];
      Pattern.Alternative_Anchors := [others => 1];
      Pattern.Alternative_Count := 0;
      Pattern.Alternative_Exact := False;
      if Source = ""
        or else not Pattern.Match.Case_Sensitive
        or else Length (Pattern.Required_Literal) > 0
      then
         return;
      end if;

      if Source (Position) = '^' then
         Leading_Anchor := True;
         Position := Position + 1;
      end if;
      if Position > Source'Last then
         return;
      end if;
      if Source (Position) = '(' then
         Wrapped := True;
         Position := Position + 1;
         if Position <= Source'Last and then Source (Position) = '?' then
            if Position + 1 <= Source'Last and then Source (Position + 1) = ':' then
               Position := Position + 2;
            else
               return;
            end if;
         end if;
      elsif Leading_Anchor then
         --  In ^foo|bar the anchor applies only to the first alternative.
         return;
      end if;

      while Position <= Source'Last and then Valid loop
         if Source (Position) = ')' then
            Finish_Branch;
            Closing := Position;
            exit;
         elsif Source (Position) = '|' then
            Saw_Alternation := True;
            Finish_Branch;
            Position := Position + 1;
         elsif Source (Position) = '\' then
            if Position = Source'Last
              or else Source (Position + 1) not in '\' | '.' | '^' | '$' | '*'
                | '+' | '?' | '(' | ')' | '[' | ']' | '{' | '}' | '|'
            then
               Valid := False;
            else
               Append (Current, Source (Position + 1));
               Position := Position + 2;
            end if;
         elsif Source (Position) in '.' | '^' | '$' | '*' | '+' | '?' | '('
           | '[' | ']' | '{' | '}'
         then
            Valid := False;
         else
            Append (Current, Source (Position));
            Position := Position + 1;
         end if;
      end loop;

      if not Wrapped and then Valid and then Position > Source'Last then
         Finish_Branch;
         Closing := Source'Last;
      end if;

      if not Valid or else not Saw_Alternation or else Closing = 0 or else Count < 2 then
         return;
      end if;
      if Wrapped
        and then Closing < Source'Last
        and then Source (Closing + 1) in '?' | '*' | '{'
      then
         return;
      end if;

      Position := (if Wrapped then Integer (Closing) + 1 else Source'Last + 1);
      while Position <= Source'Last loop
         if Source (Position) = '\' and then Position < Source'Last then
            Position := Position + 2;
         elsif Source (Position) = '|' then
            return;
         else
            Position := Position + 1;
         end if;
      end loop;

      Pattern.Alternative_Literals := Candidates;
      Pattern.Alternative_Anchors := Anchors;
      Pattern.Alternative_Count := Count;
      Pattern.Alternative_Exact := not Wrapped;
   end Cache_Alternative_Literals;

   function Cached_Literal_Find
     (Value  : String;
      Skip   : Literal_Skip_Table;
      Anchor : Positive;
      Text   : String;
      From   : Positive) return Natural
   is
      use type System.Address;
      use type System.Storage_Elements.Storage_Offset;
      Literal_Length : constant Natural := Value'Length;
   begin
      if Literal_Length = 0
        or else From > Text'Length
        or else Text'Length - From + 1 < Literal_Length
      then
         return 0;
      end if;

      declare
         Literal : String renames Value;
      begin
         if Text'Length - From + 1 >= Vector_Scan_Minimum_Bytes then
            declare
               Start : constant Integer := Text'First + From - 1;
               Found : constant System.Address :=
                 Posix_Tools.Commands.Rg.Native_Search.Find
                   (Block         => Text (Start)'Address,
                    Block_Size    => Text'Last - Start + 1,
                    Needle        => Literal (Literal'First)'Address,
                    Needle_Size   => Literal_Length,
                    Anchor_Value  => Literal (Anchor),
                    Anchor_Offset => Anchor - 1);
            begin
               return
                 (if Found = System.Null_Address
                  then 0
                  else Natural (Found - Text (Text'First)'Address) + 1);
            end;
         else
            declare
               Position : Integer := Text'First + From + Literal_Length - 2;
            begin
               while Position <= Text'Last loop
                  declare
                     Matched : Natural := 0;
                  begin
                     while Matched < Literal_Length
                       and then Text (Position - Matched) = Literal (Literal'Last - Matched)
                     loop
                        Matched := Matched + 1;
                     end loop;
                     if Matched = Literal_Length then
                        return Natural (Position - Text'First - Literal_Length + 2);
                     end if;
                     Position := Position + Skip (Text (Position));
                  end;
               end loop;
            end;
         end if;
      end;
      return 0;
   end Cached_Literal_Find;

   function Literal_Find
     (Pattern : Compiled_Pattern;
      Text    : String;
      From    : Positive := 1) return Natural is
     (Cached_Literal_Find
        (Pattern.Literal_Text (1 .. Pattern.Literal_Length),
         Pattern.Literal_Skip,
         Pattern.Literal_Anchor,
         Text,
         From));

   function Prefix_Find
     (Pattern : Compiled_Pattern;
      Text    : String;
      From    : Positive := 1) return Natural is
     (Cached_Literal_Find
        (Pattern.Prefix_Text (1 .. Pattern.Prefix_Length),
         Pattern.Prefix_Skip,
         Pattern.Prefix_Anchor,
         Text,
         From));

   function Literal_Occurs (Pattern : Compiled_Pattern; Text : String) return Boolean is
   begin
      return Literal_Find (Pattern, Text) /= 0;
   end Literal_Occurs;

   function Literal_Occurs
     (Pattern : Compiled_Pattern;
      Data    : Ada.Streams.Stream_Element_Array) return Boolean
   is
      use Ada.Strings.Unbounded;
      use type Ada.Streams.Stream_Element_Offset;
      use type System.Address;
      Literal_Length : constant Natural := Length (Pattern.Required_Literal);
   begin
      if Literal_Length = 0 or else Data'Length < Literal_Length then
         return False;
      end if;

      declare
         Literal  : constant String := To_String (Pattern.Required_Literal);
      begin
         if Data'Length >= Vector_Scan_Minimum_Bytes then
            declare
               Found : constant System.Address :=
                 Posix_Tools.Commands.Rg.Native_Search.Find
                   (Block         => Data (Data'First)'Address,
                    Block_Size    => Natural (Data'Length),
                    Needle        => Literal (Literal'First)'Address,
                    Needle_Size   => Literal_Length,
                    Anchor_Value  => Literal (Pattern.Literal_Anchor),
                    Anchor_Offset => Pattern.Literal_Anchor - 1);
            begin
               return Found /= System.Null_Address;
            end;
         else
            declare
               Position : Ada.Streams.Stream_Element_Offset :=
                 Data'First + Ada.Streams.Stream_Element_Offset (Literal_Length - 1);
            begin
               while Position <= Data'Last loop
                  declare
                     Matched : Natural := 0;
                  begin
                     while Matched < Literal_Length
                       and then Character'Val
                         (Data (Position - Ada.Streams.Stream_Element_Offset (Matched)))
                         = Literal (Literal'Last - Matched)
                     loop
                        Matched := Matched + 1;
                     end loop;
                     if Matched = Literal_Length then
                        return True;
                     end if;
                     Position := Position
                       + Ada.Streams.Stream_Element_Offset
                           (Pattern.Literal_Skip (Character'Val (Data (Position))));
                  end;
               end loop;
            end;
         end if;
      end;
      return False;
   end Literal_Occurs;

   function Alternative_Literal_Occurs
     (Pattern : Compiled_Pattern;
      Text    : String) return Boolean
   is
      use type System.Address;
   begin
      for Index in 1 .. Pattern.Alternative_Count loop
         declare
            Literal : String renames
              Pattern.Alternative_Texts (Index) (1 .. Pattern.Alternative_Lengths (Index));
            Anchor  : constant Positive := Pattern.Alternative_Anchors (Index);
         begin
            if Text'Length >= Literal'Length then
               if Text'Length >= Vector_Scan_Minimum_Bytes then
                  if Posix_Tools.Commands.Rg.Native_Search.Find
                    (Block         => Text (Text'First)'Address,
                     Block_Size    => Text'Length,
                     Needle        => Literal (Literal'First)'Address,
                     Needle_Size   => Literal'Length,
                     Anchor_Value  => Literal (Anchor),
                     Anchor_Offset => Anchor - 1) /= System.Null_Address
                  then
                     return True;
                  end if;
               else
                  for Start in Text'First .. Text'Last - Literal'Length + 1 loop
                     if Text (Start + Anchor - 1) = Literal (Anchor)
                       and then Text (Start .. Start + Literal'Length - 1) = Literal
                     then
                        return True;
                     end if;
                  end loop;
               end if;
            end if;
         end;
      end loop;
      return False;
   end Alternative_Literal_Occurs;

   function Alternative_Literal_Occurs
     (Pattern : Compiled_Pattern;
      Data    : Ada.Streams.Stream_Element_Array) return Boolean
   is
      use type Ada.Streams.Stream_Element_Offset;
      use type System.Address;
   begin
      for Index in 1 .. Pattern.Alternative_Count loop
         declare
            Literal : String renames
              Pattern.Alternative_Texts (Index) (1 .. Pattern.Alternative_Lengths (Index));
            Anchor  : constant Positive := Pattern.Alternative_Anchors (Index);
         begin
            if Data'Length >= Literal'Length then
               if Data'Length >= Vector_Scan_Minimum_Bytes then
                  if Posix_Tools.Commands.Rg.Native_Search.Find
                    (Block         => Data (Data'First)'Address,
                     Block_Size    => Natural (Data'Length),
                     Needle        => Literal (Literal'First)'Address,
                     Needle_Size   => Literal'Length,
                     Anchor_Value  => Literal (Anchor),
                     Anchor_Offset => Anchor - 1) /= System.Null_Address
                  then
                     return True;
                  end if;
               else
                  for Start in Data'First
                    .. Data'Last - Ada.Streams.Stream_Element_Offset (Literal'Length) + 1
                  loop
                     declare
                        Matches : Boolean :=
                          Character'Val
                            (Data (Start + Ada.Streams.Stream_Element_Offset (Anchor - 1)))
                          = Literal (Anchor);
                     begin
                        for Offset in 0 .. Literal'Length - 1 loop
                           Matches := Matches
                             and then Character'Val
                               (Data (Start + Ada.Streams.Stream_Element_Offset (Offset)))
                               = Literal (Literal'First + Offset);
                           exit when not Matches;
                        end loop;
                        if Matches then
                           return True;
                        end if;
                     end;
                  end loop;
               end if;
            end if;
         end;
      end loop;
      return False;
   end Alternative_Literal_Occurs;

   function Byte_Mode_Wrapper (Source : String; Fixed : Boolean) return Boolean;
   function Effective_Source (Source : String; Fixed : Boolean) return String;
   function Effective_Mode
     (Source : String; Options : Compile_Options) return Regexp.Character_Mode_Type;

   function Byte_Mode_Wrapper (Source : String; Fixed : Boolean) return Boolean is
     (not Fixed
      and then Source'Length >= 7
      and then Source (Source'First .. Source'First + 4) = "(?-u:"
      and then Source (Source'Last) = ')');

   function Effective_Source (Source : String; Fixed : Boolean) return String is
     (if Byte_Mode_Wrapper (Source, Fixed)
      then Source (Source'First + 5 .. Source'Last - 1)
      else Source);

   function Effective_Mode
     (Source : String; Options : Compile_Options) return Regexp.Character_Mode_Type is
     (if Byte_Mode_Wrapper (Source, Options.Fixed_Strings)
      then Regexp.ASCII_Mode
      else Options.Character_Mode);

   function Normalize_Multiline_Escapes
     (Source  : String;
      Enabled : Boolean) return String;

   function Normalize_Named_Captures (Source : String) return String;

   function Normalize_Named_Captures (Source : String) return String is
      use Ada.Strings.Unbounded;
      Result   : Unbounded_String;
      Position : Integer := Source'First;
      In_Class : Boolean := False;
   begin
      while Position <= Source'Last loop
         if Source (Position) = '\' and then Position < Source'Last then
            Append (Result, Source (Position));
            Append (Result, Source (Position + 1));
            Position := Position + 2;
         elsif Source (Position) = '[' then
            In_Class := True;
            Append (Result, Source (Position));
            Position := Position + 1;
         elsif Source (Position) = ']' and then In_Class then
            In_Class := False;
            Append (Result, Source (Position));
            Position := Position + 1;
         elsif not In_Class
           and then Position <= Source'Last - 3
           and then Source (Position .. Position + 3) = "(?P<"
         then
            Append (Result, "(?<");
            Position := Position + 4;
         else
            Append (Result, Source (Position));
            Position := Position + 1;
         end if;
      end loop;
      return To_String (Result);
   end Normalize_Named_Captures;

   function Normalize_Multiline_Escapes
     (Source  : String;
      Enabled : Boolean) return String
   is
      use Ada.Strings.Unbounded;
      Result : Unbounded_String;
      Index  : Integer := Source'First;
   begin
      if not Enabled then
         return Source;
      end if;

      while Index <= Source'Last loop
         if Source (Index) = '\'
           and then Index < Source'Last
           and then Source (Index + 1) = '\'
         then
            Append (Result, '\');
            Append (Result, '\');
            Index := Index + 2;
         elsif Source (Index) = '\'
           and then Index < Source'Last
           and then Source (Index + 1) = 'n'
         then
            Append (Result, ASCII.LF);
            Index := Index + 2;
         else
            Append (Result, Source (Index));
            Index := Index + 1;
         end if;
      end loop;
      return To_String (Result);
   end Normalize_Multiline_Escapes;

   function Compile_Source
     (Source   : String;
      Options  : Compile_Options;
      Anchored : Boolean)
      return Regexp.Compile_Result
   is
      Empty_Expression : constant String := "(?:)";
      Selected_Source  : constant String := Effective_Source (Source, Options.Fixed_Strings);
      Selected_Mode    : constant Regexp.Character_Mode_Type := Effective_Mode (Source, Options);
      Normalized       : constant String :=
        Normalize_Multiline_Escapes
          ((if Options.Fixed_Strings then Selected_Source else Normalize_Named_Captures (Selected_Source)),
           Options.Multiline_Anchors and then not Options.Fixed_Strings);
      Expression       : constant String :=
        (if Normalized = ""
         then Empty_Expression
         elsif Options.Fixed_Strings
         then Regexp.Escape_Literal (Normalized)
         else Normalized);
   begin
      if Anchored then
         return Regexp.Compile
           ("^(?:" & Expression & ")$", Character_Mode => Selected_Mode);
      else
         return Regexp.Compile
           (Expression, Character_Mode => Selected_Mode);
      end if;
   end Compile_Source;

   procedure Compile
     (Source     : String;
      Options    : Compile_Options;
      Pattern    : out Compiled_Pattern;
      Diagnostic : out Compile_Diagnostic)
   is
      Initial : constant Regexp.Compile_Result := Compile_Source (Source, Options, Anchored => False);
   begin
      Pattern := (others => <>);
      Diagnostic := (Engine_Status => Initial.Status, Error_Offset => Initial.Error_Offset, others => <>);

      if Initial.Status /= Regexp.Compile_Ok then
         return;
      end if;

      if not Options.Fixed_Strings then
         declare
            Policy : constant Regexp.Pattern_Policy_Diagnostic :=
              Regexp.Validate_Policy_Detail (Initial.Expression, Ripgrep_Default_Policy);
         begin
            if Policy.Status /= Regexp.Policy_Ok then
               Diagnostic.Status := Pattern_Disallowed;
               Diagnostic.Feature := Policy.Feature;
               return;
            end if;
         end;
      end if;

      declare
         Final : constant Regexp.Compile_Result :=
           (if Options.Whole_Line then Compile_Source (Source, Options, Anchored => True) else Initial);
      begin
         if Final.Status /= Regexp.Compile_Ok then
            Diagnostic.Engine_Status := Final.Status;
            Diagnostic.Error_Offset := Final.Error_Offset;
            return;
         end if;

         declare
            Size : constant Regexp.Expression_Summary :=
              Regexp.Summary (Final.Expression);
         begin
            if Size.Compiled_Bytes > Options.Regex_Size_Limit then
               Diagnostic.Status := Pattern_Regex_Size_Limit;
               return;
            elsif Size.Match_Workspace_Bytes > Options.DFA_Size_Limit then
               Diagnostic.Status := Pattern_DFA_Size_Limit;
               return;
            end if;
         end;

         Pattern.Expression := Regexp.With_Line_Break_Mode
           (Final.Expression, (if Options.CRLF then Regexp.CRLF_Line_Break else Regexp.LF_Line_Break));
         Pattern.Match :=
           (Case_Sensitive      => Options.Case_Handling = Sensitive,
            Whole_Word          => Options.Whole_Word,
            Dot_Matches_Newline => Options.Dot_Matches_Newline,
            Multiline_Anchors   => Options.Multiline_Anchors,
            Character_Mode      => Effective_Mode (Source, Options),
            others              => <>);
         Pattern.Capture_Offset := Options.Capture_Offset;
         Pattern.Direct_Literal :=
           Options.Fixed_Strings
           and then Source'Length > 0
           and then Options.Case_Handling = Sensitive
           and then not Options.Whole_Word;
         Pattern.Direct_Whole_Line := Pattern.Direct_Literal and then Options.Whole_Line;
         Pattern.Valid := True;
         Cache_Required_Literal (Pattern);
         Cache_Required_Prefix (Pattern);
         Cache_Alternative_Literals (Pattern, Source);
         Pattern.LF_Records_Independent :=
           Regexp.Records_Are_Independent (Pattern.Expression, ASCII.LF, Pattern.Match);
         Pattern.NUL_Records_Independent :=
           Regexp.Records_Are_Independent (Pattern.Expression, ASCII.NUL, Pattern.Match);
         Pattern.LF_Records_With_Empty :=
           Regexp.Records_Are_Independent (Pattern.Expression, ASCII.LF, Pattern.Match, Allow_Empty => True);
         Pattern.NUL_Records_With_Empty :=
           Regexp.Records_Are_Independent (Pattern.Expression, ASCII.NUL, Pattern.Match, Allow_Empty => True);
         Pattern.LF_Record_Printer :=
           not Regexp.Summary (Pattern.Expression).Feature.Has_Anchors
           and then Pattern.LF_Records_With_Empty;
         Pattern.NUL_Record_Printer :=
           not Regexp.Summary (Pattern.Expression).Feature.Has_Anchors
           and then Pattern.NUL_Records_With_Empty;
         Pattern.NUL_Record_Counting :=
           not Regexp.May_Consume_Byte (Pattern.Expression, ASCII.NUL, Pattern.Match);
         if Pattern.NUL_Record_Counting and then Regexp.May_Match_Empty (Pattern.Expression)
           and then not Pattern.Match.Whole_Word
           and then not Regexp.Summary (Pattern.Expression).Feature.Has_Word_Boundaries
           and then not Regexp.Summary (Pattern.Expression).Feature.Has_Lookaround
         then
            declare
               Found : constant Regexp.Match_Result :=
                 Regexp.Find_First (Pattern.Expression, String'(1 => ASCII.NUL), Pattern.Match);
            begin
               Pattern.NUL_Record_Start := Found.Status = Regexp.Match_Ok
                 and then Found.First = 1 and then Found.Last = 0;
            end;
         end if;
         Pattern.LF_Chunk_Probe_Exact :=
           Compute_Chunk_Probe_Is_Exact (Pattern, ASCII.LF);
         Pattern.NUL_Chunk_Probe_Exact :=
           Compute_Chunk_Probe_Is_Exact (Pattern, ASCII.NUL);
         Diagnostic :=
           (Status        => Pattern_Ok,
            Engine_Status => Regexp.Compile_Ok,
            Error_Offset  => 0,
            Feature       => Regexp.Policy_Feature_None);
      end;
   end Compile;

   function Find_First
     (Pattern   : Compiled_Pattern;
      Text      : String;
      Max_Steps : Natural := Regexp.Default_Max_Steps;
      Abort_Callback : Regexp.Match_Abort_Callback := null)
      return Regexp.Match_Result
   is
      use Ada.Strings.Unbounded;
      Options : Regexp.Match_Options := Pattern.Match;
   begin
      Options.Max_Steps := Max_Steps;
      Options.Abort_Callback := Abort_Callback;
      if Pattern.Direct_Literal then
         if Abort_Callback /= null and then Abort_Callback.all then
            return (Status => Regexp.Match_Limit_Exceeded, others => <>);
         end if;
         declare
            First : constant Natural := Literal_Find (Pattern, Text);
            Last  : constant Natural :=
              (if First = 0 then 0 else First + Length (Pattern.Required_Literal) - 1);
         begin
            if First = 0
              or else
                (Pattern.Direct_Whole_Line
                 and then (First /= 1 or else Last /= Text'Length))
            then
               return (Status => Regexp.No_Match, others => <>);
            end if;
            return (Status => Regexp.Match_Ok, First => First, Last => Last, Steps_Used => 0);
         end;
      end if;
      if Required_Literal_Length (Pattern) > 0 then
         if not Required_Literal_Occurs (Pattern, Text) then
            return (Status => Regexp.No_Match, others => <>);
         end if;
         if Length (Pattern.Required_Prefix) > 0 then
            declare
               Candidate : constant Natural := Prefix_Find (Pattern, Text);
            begin
               if Candidate = 0 then
                  return (Status => Regexp.No_Match, others => <>);
               end if;
               return Regexp.Find_From
                 (Pattern.Expression, Text, Candidate, Options);
            end;
         end if;
         return Regexp.Find_First (Pattern.Expression, Text, Options);
      end if;
      return Regexp.Find_First (Pattern.Expression, Text, Options);
   end Find_First;

   function Is_Valid (Pattern : Compiled_Pattern) return Boolean is
   begin
      return Pattern.Valid;
   end Is_Valid;

   function Capture_Count (Pattern : Compiled_Pattern) return Natural is
   begin
      return Regexp.Capture_Count (Pattern.Expression);
   end Capture_Count;

   function Capture_Name (Pattern : Compiled_Pattern; Index : Positive) return String is
      Buffer : String (1 .. Regexp.Max_Capture_Name_Length);
      Last   : Natural;
      Status : Regexp.Copy_Status;
   begin
      Regexp.Capture_Name (Pattern.Expression, Index, Buffer, Last, Status);
      return
        (if Status = Regexp.Copy_Ok and then Last > 0
         then Buffer (Buffer'First .. Last)
         else "");
   end Capture_Name;

   function Records_Are_Independent
     (Pattern : Compiled_Pattern; Terminator : Character; Allow_Empty : Boolean := False) return Boolean is
     (if Terminator = ASCII.LF then
        (if Allow_Empty then Pattern.LF_Records_With_Empty else Pattern.LF_Records_Independent)
      elsif Terminator = ASCII.NUL then
        (if Allow_Empty then Pattern.NUL_Records_With_Empty else Pattern.NUL_Records_Independent)
      else False);

   function Uses_Record_Printer
     (Pattern : Compiled_Pattern; Terminator : Character) return Boolean is
     (if Terminator = ASCII.LF then Pattern.LF_Record_Printer
      elsif Terminator = ASCII.NUL then Pattern.NUL_Record_Printer
      else False);

   function Uses_Record_Counting
     (Pattern : Compiled_Pattern; Terminator : Character) return Boolean is
     (if Terminator = ASCII.LF then Pattern.LF_Record_Printer
      elsif Terminator = ASCII.NUL then Pattern.NUL_Record_Counting
      else False);

   function Matches_NUL_Record_Start (Pattern : Compiled_Pattern) return Boolean is
     (Pattern.NUL_Record_Start);

   function Required_Literal_Length (Pattern : Compiled_Pattern) return Natural is
      Result : Natural := Ada.Strings.Unbounded.Length (Pattern.Required_Literal);
   begin
      for Index in 1 .. Pattern.Alternative_Count loop
         Result := Natural'Max (Result, Pattern.Alternative_Lengths (Index));
      end loop;
      return Result;
   end Required_Literal_Length;

   function Required_Literal_Occurs
     (Pattern : Compiled_Pattern;
      Text    : String) return Boolean
   is
   begin
      return
        (if Ada.Strings.Unbounded.Length (Pattern.Required_Literal) > 0
         then Literal_Occurs (Pattern, Text)
         else Alternative_Literal_Occurs (Pattern, Text));
   end Required_Literal_Occurs;

   function Required_Literal_Occurs
     (Pattern : Compiled_Pattern;
      Data    : Ada.Streams.Stream_Element_Array) return Boolean
   is
   begin
      return
        (if Ada.Strings.Unbounded.Length (Pattern.Required_Literal) > 0
         then Literal_Occurs (Pattern, Data)
         else Alternative_Literal_Occurs (Pattern, Data));
   end Required_Literal_Occurs;

   function Literal_Occurrence_Is_Match
     (Pattern           : Compiled_Pattern;
      Record_Terminator : Character) return Boolean
   is
      Literal : constant String :=
        Ada.Strings.Unbounded.To_String (Pattern.Required_Literal);
   begin
      if Pattern.Direct_Literal
        and then not Pattern.Direct_Whole_Line
        and then Literal /= ""
        and then (for all Item of Literal => Item /= Record_Terminator)
      then
         return True;
      end if;
      if not Pattern.Alternative_Exact
        or else Pattern.Match.Whole_Word
        or else Regexp.Is_Anchored (Pattern.Expression)
      then
         return False;
      end if;
      for Index in 1 .. Pattern.Alternative_Count loop
         if Pattern.Alternative_Lengths (Index) = 0
           or else
             (for some Offset in 1 .. Pattern.Alternative_Lengths (Index) =>
                Pattern.Alternative_Texts (Index) (Offset) = Record_Terminator)
         then
            return False;
         end if;
      end loop;
      return Pattern.Alternative_Count > 0;
   end Literal_Occurrence_Is_Match;

   function Compute_Chunk_Probe_Is_Exact
     (Pattern           : Compiled_Pattern;
      Record_Terminator : Character) return Boolean
   is
   begin
      if Pattern.Match.Whole_Word then
         return False;
      elsif Regexp.Is_Deterministic_Terminal_Run (Pattern.Expression) then
         return Regexp.Deterministic_Terminal_Run_Excludes
           (Pattern.Expression, Record_Terminator, Pattern.Match);
      elsif Pattern.Prefix_Length = 0
        or else not Regexp.Is_Deterministic_Terminal_Plus (Pattern.Expression)
        or else
          (for some Index in 1 .. Pattern.Prefix_Length =>
             Pattern.Prefix_Text (Index) = Record_Terminator)
      then
         return False;
      end if;

      --  The recognised expression ends in one repeated consuming node.  If
      --  prefix + terminator does not match, that node cannot cross records.
      return Regexp.Find_First
        (Pattern.Expression,
         Pattern.Prefix_Text (1 .. Pattern.Prefix_Length) & Record_Terminator,
         Pattern.Match).Status = Regexp.No_Match;
   end Compute_Chunk_Probe_Is_Exact;

   function Chunk_Probe_Is_Exact
     (Pattern           : Compiled_Pattern;
      Record_Terminator : Character) return Boolean is
     (if Record_Terminator = ASCII.LF
      then Pattern.LF_Chunk_Probe_Exact
      elsif Record_Terminator = ASCII.NUL
      then Pattern.NUL_Chunk_Probe_Exact
      else False);

   function Chunk_Probe_Overlap (Pattern : Compiled_Pattern) return Natural is
   begin
      if Regexp.Is_Deterministic_Terminal_Run (Pattern.Expression) then
         return Regexp.Deterministic_Terminal_Run_Overlap (Pattern.Expression);
      end if;
      --  Retain the prefix plus the maximum three continuation bytes needed
      --  to confirm one UTF-8 code point following it across a chunk boundary.
      return Pattern.Prefix_Length + 3;
   end Chunk_Probe_Overlap;

   function Chunk_Contains_Match
     (Pattern : Compiled_Pattern;
      Data    : Ada.Streams.Stream_Element_Array) return Boolean
   is
      Minimum   : Natural;
      Low       : Character;
      High      : Character;
      Available : Boolean;
   begin
      if Data'Length = 0 then
         return False;
      end if;
      Regexp.Deterministic_ASCII_Terminal_Range
        (Pattern.Expression, Pattern.Match, Minimum, Low, High, Available);
      if Available then
         return Posix_Tools.Commands.Rg.Native_Search.Contains_ASCII_Run
           (Data (Data'First)'Address,
            Natural (Data'Length),
            Low,
            High,
            Positive (Minimum));
      end if;
      declare
         Text : String (1 .. Natural (Data'Length));
         for Text'Address use Data (Data'First)'Address;
         pragma Import (Ada, Text);
      begin
         return Find_First (Pattern, Text).Status = Regexp.Match_Ok;
      end;
   end Chunk_Contains_Match;

   function Chunk_Contains_Anchored_Match
     (Pattern       : Compiled_Pattern;
      Data          : Ada.Streams.Stream_Element_Array;
      At_File_Start : Boolean) return Boolean
   is
      Options : Regexp.Match_Options := Pattern.Match;
   begin
      if Data'Length = 0
        or else not Regexp.Is_Deterministic_Anchored_Star (Pattern.Expression)
      then
         return False;
      end if;
      Options.Multiline_Anchors := True;
      declare
         Text : String (1 .. Natural (Data'Length));
         for Text'Address use Data (Data'First)'Address;
         pragma Import (Ada, Text);
         Candidate : Natural := Literal_Find (Pattern, Text);
      begin
         while Candidate /= 0 loop
            declare
               Record_Start : Positive := Positive (Candidate);
            begin
               while Record_Start > Text'First
                 and then Text (Record_Start - 1) not in ASCII.LF | ASCII.CR
               loop
                  Record_Start := Record_Start - 1;
               end loop;
               if (Record_Start > Text'First or else At_File_Start)
                 and then Regexp.Find_From
                   (Pattern.Expression, Text, Record_Start, Options).Status = Regexp.Match_Ok
               then
                  return True;
               end if;
            end;
            exit when Candidate = Text'Length;
            Candidate := Literal_Find (Pattern, Text, Positive (Candidate + 1));
         end loop;
         return False;
      end;
   end Chunk_Contains_Anchored_Match;

   function Supports_Raw_Record_Count
     (Pattern           : Compiled_Pattern;
      Record_Terminator : Character) return Boolean
   is
      Minimum   : Natural;
      Low       : Character;
      High      : Character;
      Available : Boolean;
   begin
      Regexp.Deterministic_ASCII_Terminal_Range
        (Pattern.Expression, Pattern.Match, Minimum, Low, High, Available);
      return
        Available
        and then Minimum > 0
        and then Regexp.Deterministic_Terminal_Run_Excludes
          (Pattern.Expression, Record_Terminator, Pattern.Match);
   end Supports_Raw_Record_Count;

   procedure Count_Raw_Records
     (Pattern           : Compiled_Pattern;
      Data              : Ada.Streams.Stream_Element_Array;
      Record_Terminator : Character;
      State             : in out Raw_Record_Count_State;
      Contains_Nul      : out Boolean)
   is
      use type System.Address;
      use System.Storage_Elements;
      Minimum   : Natural;
      Low       : Character;
      High      : Character;
      Available : Boolean;

      procedure Add_Matched_Record;

      procedure Add_Matched_Record is
      begin
         if State.Matched_Records < Natural'Last then
            State.Matched_Records := State.Matched_Records + 1;
         end if;
         State.Record_Matched := False;
         State.Run_Length := 0;
      end Add_Matched_Record;
   begin
      Contains_Nul := False;
      if Data'Length = 0 then
         return;
      end if;

      Regexp.Deterministic_ASCII_Terminal_Range
        (Pattern.Expression, Pattern.Match, Minimum, Low, High, Available);
      if not Available or else Minimum = 0 then
         return;
      end if;

      declare
         Text : String (1 .. Natural (Data'Length));
         for Text'Address use Data (Data'First)'Address;
         pragma Import (Ada, Text);

         function Find_Byte (From : Natural; Value : Character) return Natural;

         function Find_Byte (From : Natural; Value : Character) return Natural is
            Needle : aliased String := String'(1 => Value);
            Found  : System.Address;
         begin
            if From > Text'Last then
               return 0;
            end if;
            Found := Posix_Tools.Commands.Rg.Native_Search.Find
              (Text (Positive (From))'Address,
               Text'Last - From + 1,
               Needle'Address,
               1,
               Value,
               0);
            return
              (if Found = System.Null_Address
               then 0
               else From + Natural (Found - Text (Positive (From))'Address));
         end Find_Byte;

         Position : Natural := Text'First;
      begin
         Contains_Nul := Find_Byte (Text'First, ASCII.NUL) /= 0;
         while Position <= Text'Last loop
            if State.Record_Matched then
               declare
                  Terminator : constant Natural := Find_Byte (Position, Record_Terminator);
               begin
                  if Terminator = 0 then
                     return;
                  end if;
                  Add_Matched_Record;
                  Position := Terminator + 1;
               end;
            elsif State.Run_Length > 0 then
               while Position <= Text'Last and then Text (Positive (Position)) in Low .. High loop
                  State.Run_Length := State.Run_Length + 1;
                  Position := Position + 1;
                  if State.Run_Length >= Minimum then
                     State.Record_Matched := True;
                     exit;
                  end if;
               end loop;
               if not State.Record_Matched and then Position <= Text'Last then
                  State.Run_Length := 0;
                  Position := Position + 1;
               end if;
            else
               declare
                  Found : constant Regexp.Match_Result :=
                    Find_First (Pattern, Text (Positive (Position) .. Text'Last));
               begin
                  if Found.Status = Regexp.Match_Ok then
                     State.Record_Matched := True;
                     Position := Position + Found.Last;
                  else
                     declare
                        Index : Natural := Text'Last;
                        Tail  : Natural := 0;
                     begin
                        while Index >= Position and then Text (Positive (Index)) in Low .. High loop
                           Tail := Tail + 1;
                           exit when Index = Position;
                           Index := Index - 1;
                        end loop;
                        State.Run_Length := Natural'Min (Tail, Minimum - 1);
                     end;
                     return;
                  end if;
               end;
            end if;
         end loop;
      end;
   end Count_Raw_Records;

   procedure Finish_Raw_Record_Count (State : in out Raw_Record_Count_State) is
   begin
      if State.Record_Matched then
         if State.Matched_Records < Natural'Last then
            State.Matched_Records := State.Matched_Records + 1;
         end if;
         State.Record_Matched := False;
      end if;
      State.Run_Length := 0;
   end Finish_Raw_Record_Count;

   function Raw_Record_Count (State : Raw_Record_Count_State) return Natural is
     (State.Matched_Records);

   function Is_Deterministic_Anchored_Star
     (Pattern : Compiled_Pattern) return Boolean is
     (Regexp.Is_Deterministic_Anchored_Star (Pattern.Expression));

   procedure Start
     (Pattern : aliased in Compiled_Pattern;
      Cursor  : out Match_Cursor;
      Abort_Callback : Regexp.Match_Abort_Callback := null;
      From : Positive := 1) is
      Options : Regexp.Match_Options := Pattern.Match;
   begin
      Cursor.Direct_From := From;
      Cursor.Planned_From := From;
      Cursor.Abort_Callback := Abort_Callback;
      if Pattern.Direct_Literal then
         Cursor.Direct := Pattern'Unchecked_Access;
         Cursor.Planned := null;
         return;
      end if;
      Cursor.Direct := null;
      if Ada.Strings.Unbounded.Length (Pattern.Required_Prefix) > 0 then
         Cursor.Planned := Pattern'Unchecked_Access;
         return;
      end if;
      Cursor.Planned := null;
      Options.Abort_Callback := Abort_Callback;
      Regexp.Start (Cursor.Engine, Pattern.Expression, From => From, Options => Options);
   end Start;

   procedure Next
     (Cursor : in out Match_Cursor;
      Text   : String;
      Found  : out Regexp.Match_Result) is
   begin
      if Cursor.Direct /= null then
         if Cursor.Abort_Callback /= null and then Cursor.Abort_Callback.all then
            Found := (Status => Regexp.Match_Limit_Exceeded, others => <>);
            return;
         end if;
         declare
            First : constant Natural :=
              Literal_Find (Cursor.Direct.all, Text, Cursor.Direct_From);
            Last  : constant Natural :=
              (if First = 0
               then 0
               else First + Ada.Strings.Unbounded.Length
                 (Cursor.Direct.Required_Literal) - 1);
         begin
            if First = 0
              or else
                (Cursor.Direct.Direct_Whole_Line
                 and then (First /= 1 or else Last /= Text'Length))
            then
               Found := (Status => Regexp.No_Match, others => <>);
            else
               Found :=
                 (Status => Regexp.Match_Ok,
                  First => First,
                  Last => Last,
                  Steps_Used => 0);
               Cursor.Direct_From := Last + 1;
            end if;
         end;
         return;
      end if;
      if Cursor.Planned /= null then
         if Cursor.Abort_Callback /= null and then Cursor.Abort_Callback.all then
            Found := (Status => Regexp.Match_Limit_Exceeded, others => <>);
            return;
         end if;
         declare
            Candidate : constant Natural :=
              Prefix_Find (Cursor.Planned.all, Text, Cursor.Planned_From);
            Options : Regexp.Match_Options := Cursor.Planned.Match;
         begin
            if Candidate = 0 then
               Found := (Status => Regexp.No_Match, others => <>);
               return;
            end if;
            Options.Abort_Callback := Cursor.Abort_Callback;
            Found := Regexp.Find_From
              (Cursor.Planned.Expression, Text, Candidate, Options);
            if Found.Status = Regexp.Match_Ok then
               Cursor.Planned_From := Found.Last + 1;
            end if;
         end;
         return;
      end if;
      Regexp.Next (Cursor.Engine, Text, Found);
   end Next;

   procedure Next_With_Captures
     (Cursor   : in out Match_Cursor;
      Text     : String;
      Found    : out Regexp.Match_Result;
      Captures : out Regexp.Capture_Buffer;
      Count    : out Natural;
      Last_Start : Natural := Natural'Last) is
   begin
      if Cursor.Direct /= null then
         Captures := [others => (First => 0, Last => 0)];
         Count := 0;
         if Cursor.Direct_From > Last_Start then
            Found := (Status => Regexp.No_Match, others => <>);
         else
            Next (Cursor, Text, Found);
            if Found.Status = Regexp.Match_Ok and then Found.First > Last_Start then
               Found := (Status => Regexp.No_Match, others => <>);
            end if;
         end if;
         return;
      end if;
      if Cursor.Planned /= null then
         if Cursor.Abort_Callback /= null and then Cursor.Abort_Callback.all then
            Found := (Status => Regexp.Match_Limit_Exceeded, others => <>);
            Captures := [others => (First => 0, Last => 0)];
            Count := 0;
            return;
         end if;
         declare
            Candidate : constant Natural :=
              Prefix_Find (Cursor.Planned.all, Text, Cursor.Planned_From);
            Options : Regexp.Match_Options := Cursor.Planned.Match;
         begin
            if Candidate = 0 or else Candidate > Last_Start then
               Found := (Status => Regexp.No_Match, others => <>);
               Captures := [others => (First => 0, Last => 0)];
               Count := 0;
               return;
            end if;
            Options.Abort_Callback := Cursor.Abort_Callback;
            Regexp.Find_From_With_Captures
              (Cursor.Planned.Expression,
               Text,
               Candidate,
               Found,
               Captures,
               Count,
               Options,
               Last_Start);
            if Found.Status = Regexp.Match_Ok then
               Cursor.Planned_From := Found.Last + 1;
            end if;
         end;
         return;
      end if;
      Regexp.Next_With_Captures (Cursor.Engine, Text, Found, Captures, Count, Last_Start);
   end Next_With_Captures;

   procedure Append_Replacement
     (Pattern        : Compiled_Pattern;
      Text           : String;
      Found          : Regexp.Match_Result;
      Captures       : Regexp.Capture_Buffer;
      Capture_Count  : Natural;
      Template       : String;
      Output         : in out Ada.Strings.Unbounded.Unbounded_String;
      Maximum_Length : Natural;
      Status         : out Replacement_Status)
   is
      use Ada.Strings.Unbounded;
      Position : Integer := Template'First;

      procedure Append_Bounded (Value : String);
      procedure Append_Capture (Name : String);

      procedure Append_Bounded (Value : String) is
      begin
         if Value'Length > Maximum_Length - Natural'Min (Length (Output), Maximum_Length) then
            Status := Replacement_Too_Large;
         else
            Append (Output, Value);
         end if;
      end Append_Bounded;

      procedure Append_Capture (Name : String) is
         Index : Natural := 0;
         Span  : Regexp.Text_Range;
      begin
         if Name = "0" then
            Span := (First => Found.First, Last => Found.Last);
         elsif Name'Length > 0
           and then (for all Item of Name => Item in '0' .. '9')
         then
            begin
               Index := Natural'Value (Name);
            exception
               when Constraint_Error =>
                  Index := 0;
            end;
            if Index > Pattern.Capture_Offset
              and then Index - Pattern.Capture_Offset in 1 .. Capture_Count
            then
               Span := Captures (Index - Pattern.Capture_Offset);
            else
               Span := (0, 0);
            end if;
         else
            Index := Regexp.Capture_Index (Pattern.Expression, Name);
            if Index in 1 .. Capture_Count then
               Span := Captures (Index);
            else
               Span := (0, 0);
            end if;
         end if;

         if Span.First > 0 and then Span.Last >= Span.First then
            Append_Bounded
              (Text
                 (Text'First + Span.First - 1
                  .. Text'First + Span.Last - 1));
         end if;
      end Append_Capture;
   begin
      Status := Replacement_Ok;
      while Position <= Template'Last and then Status = Replacement_Ok loop
         if Template (Position) /= '$' then
            Append_Bounded (String'(1 => Template (Position)));
            Position := Position + 1;
         elsif Position = Template'Last then
            Append_Bounded ("$");
            Position := Position + 1;
         elsif Template (Position + 1) = '$' then
            Append_Bounded ("$");
            Position := Position + 2;
         elsif Template (Position + 1) = '{' then
            declare
               Closing : Integer := Position + 2;
            begin
               while Closing <= Template'Last and then Template (Closing) /= '}' loop
                  Closing := Closing + 1;
               end loop;
               if Closing > Template'Last or else Closing = Position + 2 then
                  Append_Bounded ("$");
                  Position := Position + 1;
               else
                  Append_Capture (Template (Position + 2 .. Closing - 1));
                  Position := Closing + 1;
               end if;
            end;
         elsif Template (Position + 1) in 'A' .. 'Z'
           | 'a' .. 'z'
           | '0' .. '9'
           | '_'
         then
            declare
               Last : Integer := Position + 1;
            begin
               while Last < Template'Last
                 and then Template (Last + 1) in 'A' .. 'Z'
                   | 'a' .. 'z'
                   | '0' .. '9'
                   | '_'
               loop
                  Last := Last + 1;
               end loop;
               Append_Capture (Template (Position + 1 .. Last));
               Position := Last + 1;
            end;
         else
            Append_Bounded ("$");
            Position := Position + 1;
         end if;
      end loop;
   end Append_Replacement;
end Posix_Tools.Commands.Rg.Patterns;
