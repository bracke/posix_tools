with Regexp;
with Ada.Streams;
with Ada.Strings.Unbounded;

--  The ripgrep-compatible policy and matching adapter over Regexp.
package Posix_Tools.Commands.Rg.Patterns is
   type Case_Mode is (Sensitive, Insensitive);

   type Compile_Options is record
      Fixed_Strings       : Boolean := False;
      Case_Handling       : Case_Mode := Sensitive;
      Whole_Word          : Boolean := False;
      Whole_Line          : Boolean := False;
      Dot_Matches_Newline : Boolean := False;
      Multiline_Anchors   : Boolean := False;
      CRLF               : Boolean := False;
      Character_Mode      : Regexp.Character_Mode_Type := Regexp.UTF_8_Mode;
      Capture_Offset      : Natural := 0;
      Regex_Size_Limit    : Natural := 10 * 1024 * 1024;
      DFA_Size_Limit      : Natural := 10 * 1024 * 1024;
   end record;

   type Pattern_Status is
     (Pattern_Ok,
      Pattern_Invalid,
      Pattern_Disallowed,
      Pattern_Regex_Size_Limit,
      Pattern_DFA_Size_Limit);

   type Compile_Diagnostic is record
      Status       : Pattern_Status := Pattern_Invalid;
      Engine_Status : Regexp.Compile_Status := Regexp.Empty_Pattern;
      Error_Offset : Natural := 0;
      Feature      : Regexp.Policy_Feature := Regexp.Policy_Feature_None;
   end record;

   type Compiled_Pattern is private;
   type Compiled_Pattern_Array is array (Positive range <>) of aliased Compiled_Pattern;
   type Match_Cursor is private;
   type Match_Cursor_Array is array (Positive range <>) of Match_Cursor;

   --  Compile Source under the default ripgrep syntax policy. Backreferences,
   --  lookaround, atomic groups, and possessive quantifiers are rejected.
   procedure Compile
     (Source     : String;
      Options    : Compile_Options;
      Pattern    : out Compiled_Pattern;
      Diagnostic : out Compile_Diagnostic);

   function Is_Valid (Pattern : Compiled_Pattern) return Boolean;
   function Capture_Count (Pattern : Compiled_Pattern) return Natural;
   function Capture_Name (Pattern : Compiled_Pattern; Index : Positive) return String
     with Pre => Is_Valid (Pattern) and then Index <= Capture_Count (Pattern);

   function Records_Are_Independent
     (Pattern : Compiled_Pattern; Terminator : Character; Allow_Empty : Boolean := False) return Boolean;

   --  Record-style printing includes empty fragments. Line anchors and
   --  consuming the terminator require the multiline printer instead.
   function Uses_Record_Printer
     (Pattern : Compiled_Pattern; Terminator : Character) return Boolean;

   --  NUL-delimited counts depend on NUL consumption even when anchors
   --  still require the full subject for matching.
   function Uses_Record_Counting
     (Pattern : Compiled_Pattern; Terminator : Character) return Boolean;

   --  An empty match before NUL, independent of word or lookaround context,
   --  needs record-local selection. EOF-only matches do not establish it.
   function Matches_NUL_Record_Start (Pattern : Compiled_Pattern) return Boolean;

   function Required_Literal_Length (Pattern : Compiled_Pattern) return Natural;
   function Required_Literal_Occurs
     (Pattern : Compiled_Pattern;
      Text    : String) return Boolean;
   function Required_Literal_Occurs
     (Pattern : Compiled_Pattern;
      Data    : Ada.Streams.Stream_Element_Array) return Boolean;
   function Literal_Occurrence_Is_Match
     (Pattern           : Compiled_Pattern;
      Record_Terminator : Character) return Boolean;
   --  Whether finding the cached literal in a raw input buffer proves that
   --  Pattern matches one complete record, without invoking the regexp VM.
   --  A zero length means that no sound literal prefilter is available.

   function Chunk_Probe_Is_Exact
     (Pattern           : Compiled_Pattern;
      Record_Terminator : Character) return Boolean;
   --  Whether a raw chunk can be searched exactly for this pattern. This is
   --  limited to deterministic prefix-plus-terminal-repeat expressions that
   --  cannot consume the record terminator.

   function Chunk_Probe_Overlap (Pattern : Compiled_Pattern) return Natural;

   function Chunk_Contains_Match
     (Pattern : Compiled_Pattern;
      Data    : Ada.Streams.Stream_Element_Array) return Boolean;

   function Chunk_Contains_Anchored_Match
     (Pattern       : Compiled_Pattern;
      Data          : Ada.Streams.Stream_Element_Array;
      At_File_Start : Boolean) return Boolean;
   --  Conservatively prove an anchored-star record match in a raw chunk.
   --  A False result is inconclusive at chunk boundaries.

   function Is_Deterministic_Anchored_Star (Pattern : Compiled_Pattern) return Boolean;

   type Raw_Record_Count_State is private;

   function Supports_Raw_Record_Count
     (Pattern           : Compiled_Pattern;
      Record_Terminator : Character) return Boolean;

   procedure Count_Raw_Records
     (Pattern           : Compiled_Pattern;
      Data              : Ada.Streams.Stream_Element_Array;
      Record_Terminator : Character;
      State             : in out Raw_Record_Count_State;
      Contains_Nul      : out Boolean);

   procedure Finish_Raw_Record_Count (State : in out Raw_Record_Count_State);
   function Raw_Record_Count (State : Raw_Record_Count_State) return Natural;
   --  Count matching records directly in adjacent raw chunks. This exact path
   --  is available only for deterministic ASCII terminal ranges that cannot
   --  consume the selected record terminator.

   --  Find the first match. Offsets in the result are byte offsets, including
   --  in UTF-8 mode.
   function Find_First
     (Pattern   : Compiled_Pattern;
      Text      : String;
      Max_Steps : Natural := Regexp.Default_Max_Steps;
      Abort_Callback : Regexp.Match_Abort_Callback := null)
      return Regexp.Match_Result
      with Pre => Is_Valid (Pattern);

   --  From is a one-based byte offset relative to Text'First. Anchors still
   --  observe the full subject when iteration begins after its first byte.
   procedure Start
     (Pattern : aliased in Compiled_Pattern;
      Cursor  : out Match_Cursor;
      Abort_Callback : Regexp.Match_Abort_Callback := null;
      From : Positive := 1)
     with Pre => Is_Valid (Pattern);

   procedure Next
     (Cursor : in out Match_Cursor;
      Text   : String;
      Found  : out Regexp.Match_Result);

   --  Last_Start bounds candidate start offsets while preserving the full
   --  subject for captures, anchors, and matches that cross the boundary.
   procedure Next_With_Captures
     (Cursor   : in out Match_Cursor;
      Text     : String;
      Found    : out Regexp.Match_Result;
      Captures : out Regexp.Capture_Buffer;
      Count    : out Natural;
      Last_Start : Natural := Natural'Last);

   type Replacement_Status is (Replacement_Ok, Replacement_Too_Large);

   --  Append one ripgrep replacement expansion. Capture references use the
   --  $name and ${name} syntax accepted by ripgrep rather than the native
   --  regexp replacement-template syntax.
   procedure Append_Replacement
     (Pattern        : Compiled_Pattern;
      Text           : String;
      Found          : Regexp.Match_Result;
      Captures       : Regexp.Capture_Buffer;
      Capture_Count  : Natural;
      Template       : String;
      Output         : in out Ada.Strings.Unbounded.Unbounded_String;
      Maximum_Length : Natural;
      Status         : out Replacement_Status);

private
   type Raw_Record_Count_State is record
      Matched_Records : Natural := 0;
      Run_Length      : Natural := 0;
      Record_Matched  : Boolean := False;
   end record;

   type Literal_Skip_Table is array (Character) of Natural;
   Max_Alternative_Literals : constant := 8;
   subtype Alternative_Literal_Index is Positive range 1 .. Max_Alternative_Literals;
   type Alternative_Literal_Array is
     array (Alternative_Literal_Index) of Ada.Strings.Unbounded.Unbounded_String;
   subtype Alternative_Text_Buffer is String (1 .. Regexp.Default_Max_Pattern_Length);
   type Alternative_Text_Array is array (Alternative_Literal_Index) of Alternative_Text_Buffer;
   type Alternative_Length_Array is
     array (Alternative_Literal_Index) of Natural range 0 .. Regexp.Default_Max_Pattern_Length;
   type Alternative_Anchor_Array is array (Alternative_Literal_Index) of Positive;

   type Compiled_Pattern is record
      Expression : Regexp.Regexp;
      Match      : Regexp.Match_Options := (Case_Sensitive => True, others => <>);
      Required_Literal : Ada.Strings.Unbounded.Unbounded_String;
      Literal_Text : String (1 .. Regexp.Default_Max_Pattern_Length) :=
        [others => Character'Val (0)];
      Literal_Length : Natural range 0 .. Regexp.Default_Max_Pattern_Length := 0;
      Literal_Skip : Literal_Skip_Table := [others => 1];
      Literal_Anchor : Positive := 1;
      Required_Prefix : Ada.Strings.Unbounded.Unbounded_String;
      Prefix_Text : String (1 .. Regexp.Default_Max_Pattern_Length) :=
        [others => Character'Val (0)];
      Prefix_Length : Natural range 0 .. Regexp.Default_Max_Pattern_Length := 0;
      Prefix_Skip : Literal_Skip_Table := [others => 1];
      Prefix_Anchor : Positive := 1;
      Alternative_Literals : Alternative_Literal_Array;
      Alternative_Texts    : Alternative_Text_Array :=
        [others => [others => Character'Val (0)]];
      Alternative_Lengths  : Alternative_Length_Array := [others => 0];
      Alternative_Anchors  : Alternative_Anchor_Array := [others => 1];
      Alternative_Count    : Natural range 0 .. Max_Alternative_Literals := 0;
      Alternative_Exact    : Boolean := False;
      LF_Records_Independent : Boolean := False;
      NUL_Records_Independent : Boolean := False;
      LF_Records_With_Empty : Boolean := False;
      NUL_Records_With_Empty : Boolean := False;
      LF_Record_Printer : Boolean := False;
      NUL_Record_Printer : Boolean := False;
      NUL_Record_Counting : Boolean := False;
      NUL_Record_Start : Boolean := False;
      LF_Chunk_Probe_Exact  : Boolean := False;
      NUL_Chunk_Probe_Exact : Boolean := False;
      Direct_Literal : Boolean := False;
      Direct_Whole_Line : Boolean := False;
      Capture_Offset : Natural := 0;
      Valid      : Boolean := False;
   end record;

   type Compiled_Pattern_Reference is access constant Compiled_Pattern;

   type Match_Cursor is record
      Engine : Regexp.Match_Cursor;
      Direct : Compiled_Pattern_Reference;
      Direct_From : Positive := 1;
      Planned : Compiled_Pattern_Reference;
      Planned_From : Positive := 1;
      Abort_Callback : Regexp.Match_Abort_Callback := null;
   end record;
end Posix_Tools.Commands.Rg.Patterns;
