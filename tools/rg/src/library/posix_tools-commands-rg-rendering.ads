with Ada.Containers.Vectors;
with Ada.Strings.Unbounded;
with Posix_Tools.Commands.Contexts;
with Posix_Tools.Commands.Rg.Colors;

--  Transform plain record content before applying terminal styles.
package Posix_Tools.Commands.Rg.Rendering is
   type Color_Mode is (Color_Automatic, Color_Always, Color_Never);

   type Result_Mode is
     (Matching_Lines,
      Quiet,
      Count_Lines,
      Count_Matches,
      Only_Matching,
      Files_With_Matches,
      Files_Without_Match);

   type Format is record
      Suppress_Output : Boolean := False;
      Prefix_Name      : Boolean := False;
      Show_Line_Number : Boolean := False;
      Show_Column      : Boolean := False;
      Show_Byte_Offset : Boolean := False;
      Heading          : Boolean := False;
      Trim             : Boolean := False;
      Max_Columns      : Natural := Natural'Last;
      Max_Columns_Preview : Boolean := False;
      Null_Pathnames   : Boolean := False;
      Match_Separator  : Ada.Strings.Unbounded.Unbounded_String :=
        Ada.Strings.Unbounded.To_Unbounded_String (":");
      Context_Field_Separator : Ada.Strings.Unbounded.Unbounded_String :=
        Ada.Strings.Unbounded.To_Unbounded_String ("-");
      Path_Separator   : Character := '/';
      Rewrite_Path_Separator : Boolean := False;
      Record_Terminator : Character := ASCII.LF;
      CRLF : Boolean := False;
      Color             : Color_Mode := Color_Automatic;
      Destination_Is_Terminal : Boolean := False;
      Colors            : Posix_Tools.Commands.Rg.Colors.Palette :=
        Posix_Tools.Commands.Rg.Colors.Default_Palette;
      Hyperlink_Format  : Ada.Strings.Unbounded.Unbounded_String;
      Hyperlink_Host    : Ada.Strings.Unbounded.Unbounded_String;
   end record;

   function Color_Output_Enabled (Style : Format) return Boolean;
   --  Ordered, non-overlapping, one-based byte ranges into the plain line.
   --  Empty matches have Last < First and do not decorate source bytes.
   type Highlight_Span is record
      First : Positive;
      Last  : Natural;
   end record;
   package Highlight_Vectors is new Ada.Containers.Vectors
     (Index_Type => Positive, Element_Type => Highlight_Span);

   --  Existing records retain LF/NUL (and any CR in their content). New
   --  output uses the configured LF, CRLF, or NUL ending.
   function Record_Ending (Style : Format; Source_Terminator : Boolean := False) return String;

   procedure Put_Selected_Line
     (Context     : in out Posix_Tools.Commands.Contexts.Context'Class;
      Label       : String;
      Line        : Ada.Strings.Unbounded.Unbounded_String;
      Line_Number : Positive;
      Column      : Positive;
      Style       : Format;
      Count_Output : access procedure (Count : Natural) := null;
      Highlight    : Boolean := False;
      Highlights : Highlight_Vectors.Vector := Highlight_Vectors.Empty_Vector;
      Byte_Offset : Natural := 0;
      Source_Terminator : Boolean := False);

   procedure Put_Context_Line
     (Context     : in out Posix_Tools.Commands.Contexts.Context'Class;
      Label       : String;
      Line        : Ada.Strings.Unbounded.Unbounded_String;
      Line_Number : Positive;
      Style       : Format;
      Count_Output : access procedure (Count : Natural) := null;
      Byte_Offset : Natural := 0;
      Source_Terminator : Boolean := False);

   procedure Put_Context_Separator
     (Context   : in out Posix_Tools.Commands.Contexts.Context'Class;
      Separator : String;
      Terminator : Character;
      Count_Output : access procedure (Count : Natural) := null;
      Style        : Format := (others => <>));

   procedure Put_Count
     (Context     : in out Posix_Tools.Commands.Contexts.Context'Class;
      Label       : String;
      Count       : Natural;
      Style       : Format);

   procedure Put_Heading
     (Context      : in out Posix_Tools.Commands.Contexts.Context'Class;
      Label        : String;
      Style        : Format;
      Count_Output : access procedure (Count : Natural) := null);

   procedure Put_Path
     (Context : in out Posix_Tools.Commands.Contexts.Context'Class;
      Label   : String;
      Terminator : Character := ASCII.LF;
      Style      : Format := (others => <>));
end Posix_Tools.Commands.Rg.Rendering;
