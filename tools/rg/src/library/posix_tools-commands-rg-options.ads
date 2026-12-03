with Posix_Tools.Arguments;
with Posix_Tools.Commands.Contexts;
with Posix_Tools.Commands.Rg.Diagnostics;
with Posix_Tools.Commands.Rg.Globs;
with Posix_Tools.Commands.Rg.Input;
with Posix_Tools.Commands.Rg.Patterns;
with Posix_Tools.Commands.Rg.Colors;
with Posix_Tools.Commands.Rg.Rendering;
with Posix_Tools.Commands.Rg.Search;
with Posix_Tools.Commands.Rg.Traversal;
with Posix_Tools.Commands.Rg.Types;
with Regexp;
private with Ada.Strings.Unbounded;

--  Deterministic command-line parsing for rg. Only options represented here
--  are accepted; later phases add options together with their semantics.
package Posix_Tools.Commands.Rg.Options is
   type Parse_Outcome is (Search_Ready, Show_Help, Show_Version, Show_Generated, Parse_Error);
   type Generation_Kind is
     (No_Generation, Man_Page, Bash_Completion, Zsh_Completion, Fish_Completion,
      PowerShell_Completion);

   type Invocation is private;

   procedure Parse
     (Context : in out Posix_Tools.Commands.Contexts.Context'Class;
      Config  : out Invocation;
      Outcome : out Parse_Outcome);

   --  Parse merged configuration/CLI arguments through the caller's services.
   procedure Parse
     (Context   : in out Posix_Tools.Commands.Contexts.Context'Class;
      Arguments : Posix_Tools.Arguments.Vector;
      Config    : out Invocation;
      Outcome   : out Parse_Outcome);

   function Discovery_Policy
     (Config     : Invocation;
      Globs      : Posix_Tools.Commands.Rg.Globs.Policy;
      Prefix_Dot : Boolean;
      Style      : Posix_Tools.Commands.Rg.Rendering.Format)
      return Posix_Tools.Commands.Rg.Traversal.Discovery_Options;

   function Configuration_Disabled (Arguments : Posix_Tools.Arguments.Vector) return Boolean;
   function Result_Policy (Config : Invocation) return Posix_Tools.Commands.Rg.Search.Result_Plan;

   function Diagnostic (Config : Invocation) return String;
   function Generation (Config : Invocation) return Generation_Kind;
   function Pattern_Count (Config : Invocation) return Natural;
   function Pattern (Config : Invocation; Index : Positive) return String
     with Pre => Index <= Pattern_Count (Config);
   function Path_Count (Config : Invocation) return Natural;
   function Path (Config : Invocation; Index : Positive) return String
     with Pre => Index <= Path_Count (Config);
   function Glob_Count (Config : Invocation) return Natural;
   function Glob (Config : Invocation; Index : Positive) return String
     with Pre => Index <= Glob_Count (Config);
   function Glob_Case_Insensitive (Config : Invocation; Index : Positive) return Boolean
     with Pre => Index <= Glob_Count (Config);
   function Has_Preprocessor (Config : Invocation) return Boolean;
   function Preprocessor (Config : Invocation) return String
     with Pre => Has_Preprocessor (Config);
   function Pre_Glob_Count (Config : Invocation) return Natural;
   function Pre_Glob (Config : Invocation; Index : Positive) return String
     with Pre => Index <= Pre_Glob_Count (Config);
   function Search_Zip (Config : Invocation) return Boolean;
   function Fixed_Strings (Config : Invocation) return Boolean;
   function Files_Only (Config : Invocation) return Boolean;
   function Type_List_Only (Config : Invocation) return Boolean;
   function Type_Filter
     (Config : Invocation) return Posix_Tools.Commands.Rg.Types.Policy;
   function Pattern_Stdin_Used (Config : Invocation) return Boolean;
   function Whole_Word (Config : Invocation) return Boolean;
   function Whole_Line (Config : Invocation) return Boolean;
   function Only_Matching (Config : Invocation) return Boolean;
   function Include_Hidden (Config : Invocation) return Boolean;
   function Use_Ignore_Files (Config : Invocation) return Boolean;
   function Use_Vcs_Ignore (Config : Invocation) return Boolean;
   function Use_Global_Ignore (Config : Invocation) return Boolean;
   function Use_Repository_Exclude (Config : Invocation) return Boolean;
   function Require_Git (Config : Invocation) return Boolean;
   function Use_Parent_Ignore (Config : Invocation) return Boolean;
   function Ignore_File_Count (Config : Invocation) return Natural;
   function Ignore_File (Config : Invocation; Index : Positive) return String
     with Pre => Index <= Ignore_File_Count (Config);
   function Ignore_File_List (Config : Invocation) return Posix_Tools.Arguments.Vector;
   function Ignore_Files_Case_Insensitive (Config : Invocation) return Boolean;
   function Follow_Links (Config : Invocation) return Boolean;
   function One_File_System (Config : Invocation) return Boolean;
   function Max_Depth (Config : Invocation) return Natural;
   function Max_File_Size (Config : Invocation) return Long_Long_Integer;
   function Sort_Order
     (Config : Invocation) return Posix_Tools.Commands.Rg.Traversal.Sort_Order;
   function Threads (Config : Invocation) return Natural;
   function Binary_Handling
     (Config : Invocation) return Posix_Tools.Commands.Rg.Search.Binary_Policy;
   function Line_Numbers
     (Config             : Invocation;
      Output_Is_Terminal : Boolean) return Boolean;
   function Columns (Config : Invocation) return Boolean;
   function Include_Zero_Counts (Config : Invocation) return Boolean;
   function Pass_Through (Config : Invocation) return Boolean;
   function CRLF (Config : Invocation) return Boolean;
   function Stop_On_Nonmatch (Config : Invocation) return Boolean;
   function Allow_Mmap (Config : Invocation) return Boolean;
   function Use_Dot_Ignore (Config : Invocation) return Boolean;
   function Character_Mode (Config : Invocation) return Regexp.Character_Mode_Type;
   function DFA_Size_Limit (Config : Invocation) return Natural;
   function Regex_Size_Limit (Config : Invocation) return Natural;
   function Byte_Offsets (Config : Invocation) return Boolean;
   function Trim_Output (Config : Invocation) return Boolean;
   function Match_Field_Separator (Config : Invocation) return String;
   function Context_Field_Separator (Config : Invocation) return String;
   function Rewrite_Path_Separator (Config : Invocation) return Boolean;
   function Path_Separator (Config : Invocation) return Character;
   function Max_Columns (Config : Invocation) return Natural;
   function Max_Columns_Preview (Config : Invocation) return Boolean;
   function Headings
     (Config             : Invocation;
      Output_Is_Terminal : Boolean) return Boolean;
   function Invert_Match (Config : Invocation) return Boolean;
   function Max_Count (Config : Invocation) return Natural;
   function Before_Context (Config : Invocation) return Natural;
   function After_Context (Config : Invocation) return Natural;
   function Context_Separator (Config : Invocation) return String;
   function Null_Pathnames (Config : Invocation) return Boolean;
   function Null_Data (Config : Invocation) return Boolean;
   function Multiline (Config : Invocation) return Boolean;
   function Multiline_Dotall (Config : Invocation) return Boolean;
   function Has_Replacement (Config : Invocation) return Boolean;
   function Replacement (Config : Invocation) return String;
   function Statistics (Config : Invocation) return Boolean;
   function Json_Output (Config : Invocation) return Boolean;
   function Diagnostics
     (Config : Invocation) return Posix_Tools.Commands.Rg.Diagnostics.Log_Level;
   function Messages (Config : Invocation) return Boolean;
   function Ignore_Messages (Config : Invocation) return Boolean;
   function Encoding
     (Config : Invocation) return Posix_Tools.Commands.Rg.Input.Encoding_Mode;
   function Color_Handling
     (Config : Invocation) return Posix_Tools.Commands.Rg.Rendering.Color_Mode;
   function Color_Palette
     (Config : Invocation) return Posix_Tools.Commands.Rg.Colors.Palette;
   function Hyperlink_Format (Config : Invocation) return String;
   function Has_Hostname_Command (Config : Invocation) return Boolean;
   function Hostname_Command (Config : Invocation) return String
     with Pre => Has_Hostname_Command (Config);
   function Mode
     (Config : Invocation) return Posix_Tools.Commands.Rg.Rendering.Result_Mode;
   function Prefix_Filename
     (Config          : Invocation;
      Automatic_Value : Boolean) return Boolean;
   function Case_Handling
     (Config : Invocation) return Posix_Tools.Commands.Rg.Patterns.Case_Mode;

private
   type Requested_Case_Mode is (Sensitive_Case, Insensitive_Case, Smart_Case);
   type Toggle_Mode is (Automatic, Enabled, Disabled);

   type Invocation is record
      Pattern_Texts : Posix_Tools.Arguments.Vector;
      Pattern_Sources : Posix_Tools.Arguments.Vector;
      Paths         : Posix_Tools.Arguments.Vector;
      Glob_Texts    : Posix_Tools.Arguments.Vector;
      Pre_Glob_Texts : Posix_Tools.Arguments.Vector;
      Pre_Command   : Ada.Strings.Unbounded.Unbounded_String;
      Search_Compressed : Boolean := False;
      Explicit_Ignore_Files : Posix_Tools.Arguments.Vector;
      All_Globs_Case_Insensitive : Boolean := False;
      Error_Text    : Posix_Tools.Arguments.Vector;
      Generate      : Generation_Kind := No_Generation;
      Fixed         : Boolean := False;
      List_Files    : Boolean := False;
      List_Types    : Boolean := False;
      File_Types    : Posix_Tools.Commands.Rg.Types.Policy;
      Used_Pattern_Stdin : Boolean := False;
      Word          : Boolean := False;
      Line          : Boolean := False;
      Hidden        : Boolean := False;
      Ignore_Files  : Boolean := True;
      Vcs_Ignore    : Boolean := True;
      Global_Ignore : Boolean := True;
      Repository_Exclude : Boolean := True;
      Git_Required  : Boolean := True;
      Dot_Ignore    : Boolean := True;
      Parent_Ignore : Boolean := True;
      Explicit_Ignore_Enabled : Boolean := True;
      Ignore_Case_Insensitive : Boolean := False;
      Follow        : Boolean := False;
      Single_Device : Boolean := False;
      Unrestricted  : Natural range 0 .. 3 := 0;
      Depth_Limit   : Natural := Natural'Last;
      File_Size_Limit : Long_Long_Integer := Long_Long_Integer'Last;
      Ordering      : Posix_Tools.Commands.Rg.Traversal.Sort_Order :=
        Posix_Tools.Commands.Rg.Traversal.Unsorted;
      Worker_Count  : Natural := 0;
      Binary_Mode   : Posix_Tools.Commands.Rg.Search.Binary_Policy :=
        Posix_Tools.Commands.Rg.Search.Detect_Binary;
      Line_Numbers  : Toggle_Mode := Automatic;
      File_Names    : Toggle_Mode := Automatic;
      Column_Number : Boolean := False;
      Include_Zero  : Boolean := False;
      Passthrough   : Boolean := False;
      Crlf_Mode     : Boolean := False;
      Stop_Nonmatch : Boolean := False;
      Mmap_Allowed  : Boolean := True;
      Line_Buffered : Boolean := False;
      Unicode       : Boolean := True;
      DFA_Bytes     : Natural := 10 * 1024 * 1024;
      Regex_Bytes   : Natural := 10 * 1024 * 1024;
      Byte_Offset   : Boolean := False;
      Trim_Lines    : Boolean := False;
      Column_Limit  : Natural := Natural'Last;
      Column_Preview : Boolean := False;
      Match_Separator : Ada.Strings.Unbounded.Unbounded_String :=
        Ada.Strings.Unbounded.To_Unbounded_String (":");
      Context_Field_Separator : Ada.Strings.Unbounded.Unbounded_String :=
        Ada.Strings.Unbounded.To_Unbounded_String ("-");
      Output_Path_Separator : Character := '/';
      Path_Separator_Set : Boolean := False;
      Heading_Mode  : Toggle_Mode := Automatic;
      Inverted      : Boolean := False;
      Match_Limit   : Natural := Natural'Last;
      Before_Lines  : Natural := 0;
      After_Lines   : Natural := 0;
      Separator     : Ada.Strings.Unbounded.Unbounded_String :=
        Ada.Strings.Unbounded.To_Unbounded_String ("--");
      Nul_Paths     : Boolean := False;
      Nul_Records   : Boolean := False;
      Multi_Record  : Boolean := False;
      Dotall        : Boolean := False;
      Replace_Set   : Boolean := False;
      Replace_Text  : Ada.Strings.Unbounded.Unbounded_String;
      Show_Statistics : Boolean := False;
      Json            : Boolean := False;
      Logging         : Posix_Tools.Commands.Rg.Diagnostics.Log_Level :=
        Posix_Tools.Commands.Rg.Diagnostics.Logging_Off;
      Show_Messages   : Boolean := True;
      Show_Ignore_Messages : Boolean := True;
      Input_Encoding  : Posix_Tools.Commands.Rg.Input.Encoding_Mode :=
        Posix_Tools.Commands.Rg.Input.Automatic_Encoding;
      Color_Output : Posix_Tools.Commands.Rg.Rendering.Color_Mode :=
        Posix_Tools.Commands.Rg.Rendering.Color_Automatic;
      Colors : Posix_Tools.Commands.Rg.Colors.Palette :=
        Posix_Tools.Commands.Rg.Colors.Default_Palette;
      Hyperlink : Ada.Strings.Unbounded.Unbounded_String;
      Hostname_Program : Ada.Strings.Unbounded.Unbounded_String;
      Quiet_Requested : Boolean := False;
      Result_Format : Posix_Tools.Commands.Rg.Rendering.Result_Mode :=
        Posix_Tools.Commands.Rg.Rendering.Matching_Lines;
      Match_Only    : Boolean := False;
      Case_Mode     : Requested_Case_Mode := Sensitive_Case;
   end record;
end Posix_Tools.Commands.Rg.Options;
