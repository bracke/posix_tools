with Posix_Tools.Presentation;
with Posix_Tools.Host_Adapters.File_System;

package body Posix_Tools.Commands.Rg.Rendering is
   use Ada.Strings.Unbounded;

   Escape : constant String := Character'Val (16#1B#) & "[";
   Reset  : constant String := Escape & "0m";

   function Positive_Image (Value : Positive) return String;
   function Natural_Image (Value : Natural) return String;
   function Display_Path (Label : String; Style : Format) return String;
   type Prepared_Line is record
      Text : Unbounded_String;
      --  Source offset and retained source length exclude any omission suffix.
      First : Positive;
      Content_Length : Natural;
      Was_Limited : Boolean;
   end record;

   function Prepare_Line
     (Text : String; Style : Format; Context_Line : Boolean) return Prepared_Line;
   function Decorate_Line
     (Line : Prepared_Line; Style : Format; Highlight : Boolean;
      Highlights : Highlight_Vectors.Vector) return String;
   function Decorate_Field
     (Text  : String;
      Style : Format;
      Role  : Posix_Tools.Commands.Rg.Colors.Output_Role) return String;
   function Decorate_Path
     (Label  : String;
      Style  : Format;
      Line   : Positive := 1;
      Column : Positive := 1) return String;

   function Color_Output_Enabled (Style : Format) return Boolean is
   begin
      case Style.Color is
         when Color_Automatic =>
            return Posix_Tools.Presentation.Color_Enabled (Style.Destination_Is_Terminal);
         when Color_Always =>
            return True;
         when Color_Never =>
            return False;
      end case;
   end Color_Output_Enabled;

   function Decorate_Field
     (Text  : String;
      Style : Format;
      Role  : Posix_Tools.Commands.Rg.Colors.Output_Role) return String
   is
      Item : constant Posix_Tools.Commands.Rg.Colors.Text_Style :=
        Posix_Tools.Commands.Rg.Colors.Style (Style.Colors, Role);
   begin
      if Text'Length = 0
        or else not Posix_Tools.Commands.Rg.Colors.Enabled (Item)
        or else not Color_Output_Enabled (Style)
      then
         return Text;
      end if;
      return Posix_Tools.Commands.Rg.Colors.Prefix (Item) & Text & Reset;
   end Decorate_Field;

   function Decorate_Path
     (Label  : String;
      Style  : Format;
      Line   : Positive := 1;
      Column : Positive := 1) return String
   is
      Template : constant String := To_String (Style.Hyperlink_Format);
      Display  : constant String := Display_Path (Label, Style);
      OSC      : constant String := Character'Val (16#1B#) & "]8;;";
      ST       : constant String := Character'Val (16#1B#) & "\";

      function Image (Value : Positive) return String is
         Result : constant String := Positive'Image (Value);
      begin
         return Result (Result'First + 1 .. Result'Last);
      end Image;

      function Encoded_Path return String is
         Source : constant String := Posix_Tools.Host_Adapters.File_System.Full_Name (Label);
         Result : Unbounded_String;
         Hex    : constant String := "0123456789ABCDEF";
      begin
         if Source'Length = 0 then
            return "";
         end if;
         if Source (Source'First) /= '/' and then Source (Source'First) /= '\' then
            Append (Result, '/');
         end if;
         for Item of Source loop
            if Item in 'A' .. 'Z' | 'a' .. 'z' | '0' .. '9' | '-' | '.' | '_' | '~' | '/' | ':' | '\' then
               Append (Result, (if Item = '\' then '/' else Item));
            else
               declare
                  Value : constant Natural := Character'Pos (Item);
               begin
                  Append (Result, '%');
                  Append (Result, Hex (Hex'First + Value / 16));
                  Append (Result, Hex (Hex'First + Value mod 16));
               end;
            end if;
         end loop;
         return To_String (Result);
      end Encoded_Path;

      function Expand return String is
         Result : Unbounded_String;
         Index  : Positive := Template'First;
      begin
         while Index <= Template'Last loop
            if Index + 5 <= Template'Last and then Template (Index .. Index + 5) = "{path}" then
               Append (Result, Encoded_Path);
               Index := Index + 6;
            elsif Index + 5 <= Template'Last and then Template (Index .. Index + 5) = "{host}" then
               Append (Result, To_String (Style.Hyperlink_Host));
               Index := Index + 6;
            elsif Index + 5 <= Template'Last and then Template (Index .. Index + 5) = "{line}" then
               Append (Result, Image (Line));
               Index := Index + 6;
            elsif Index + 7 <= Template'Last and then Template (Index .. Index + 7) = "{column}" then
               Append (Result, Image (Column));
               Index := Index + 8;
            elsif Index + 10 <= Template'Last and then Template (Index .. Index + 10) = "{wslprefix}" then
               Index := Index + 11;
            else
               Append (Result, Template (Index));
               Index := Index + 1;
            end if;
         end loop;
         return To_String (Result);
      end Expand;

      Styled : constant String :=
        Decorate_Field (Display, Style, Posix_Tools.Commands.Rg.Colors.Path_Role);
   begin
      if Template'Length = 0 or else not Color_Output_Enabled (Style) or else Label = "<stdin>" then
         return Styled;
      end if;
      return OSC & Expand & ST & Styled & OSC & ST;
   end Decorate_Path;

   function Highlight_Match (Text : String; Style : Format) return String is
   begin
      if Text'Length = 0 then
         return Text;
      end if;
      return Decorate_Field (Text, Style, Posix_Tools.Commands.Rg.Colors.Match_Role);
   end Highlight_Match;

   function Highlight_Text (Text : String; Style : Format) return String is
   begin
      return Decorate_Field (Text, Style, Posix_Tools.Commands.Rg.Colors.Highlight_Role);
   end Highlight_Text;

   function Positive_Image (Value : Positive) return String is
      Result : constant String := Positive'Image (Value);
   begin
      return Result (Result'First + 1 .. Result'Last);
   end Positive_Image;

   function Natural_Image (Value : Natural) return String is
      Result : constant String := Natural'Image (Value);
   begin
      return Result (Result'First + 1 .. Result'Last);
   end Natural_Image;

   function Display_Path (Label : String; Style : Format) return String is
      Result : String := Label;
   begin
      if Style.Rewrite_Path_Separator then
         for Item of Result loop
            if Item = '/' or else Item = '\' then
               Item := Style.Path_Separator;
            end if;
         end loop;
      end if;
      return Result;
   end Display_Path;

   function Prepare_Line
     (Text : String; Style : Format; Context_Line : Boolean) return Prepared_Line
   is
      First : Positive := Text'First;
   begin
      if Style.Trim then
         while First <= Text'Last and then Text (First) in ' ' | ASCII.HT loop
            First := First + 1;
         end loop;
      end if;
      declare
         Raw_Text : constant String := Text (First .. Text'Last);
         Was_Limited : constant Boolean := Raw_Text'Length > Style.Max_Columns;
         Content_Length : constant Natural :=
           (if not Was_Limited then Raw_Text'Length
            elsif Style.Max_Columns_Preview then Style.Max_Columns
            else 0);
         Suffix : constant String :=
           (if not Was_Limited then ""
            elsif not Style.Max_Columns_Preview then
              (if Context_Line then "[Omitted long context line]" else "[Omitted long matching line]")
            elsif Content_Length = 0 then "[... omitted end of long line]"
            else " [... omitted end of long line]");
      begin
         return
           (Text => To_Unbounded_String (Raw_Text (First .. First + Content_Length - 1) & Suffix),
            First => First, Content_Length => Content_Length, Was_Limited => Was_Limited);
      end;
   end Prepare_Line;

   function Decorate_Line
     (Line : Prepared_Line; Style : Format; Highlight : Boolean;
      Highlights : Highlight_Vectors.Vector) return String
   is
      Text : constant String := To_String (Line.Text);
      Result : Unbounded_String;
      Position : Positive := Text'First;
   begin
      if not Color_Output_Enabled (Style) or else (not Highlight and then Highlights.Is_Empty) then
         return Text;
      end if;
      if Highlight then
         Append (Result, Highlight_Match (Text (1 .. Line.Content_Length), Style));
      else
         for Span of Highlights loop
            declare
               First : constant Positive := Positive'Max (Span.First, Line.First);
               Last : constant Natural := Natural'Min (Span.Last, Line.First + Line.Content_Length - 1);
            begin
               if First <= Last then
                  declare
                     Local_First : constant Positive := First - Line.First + 1;
                     Local_Last : constant Positive := Last - Line.First + 1;
                  begin
                     Append (Result, Highlight_Text (Text (Position .. Local_First - 1), Style));
                     Append (Result, Highlight_Match (Text (Local_First .. Local_Last), Style));
                     Position := Local_Last + 1;
                  end;
               end if;
            end;
         end loop;
         Append (Result, Highlight_Text (Text (Position .. Line.Content_Length), Style));
      end if;
      Append (Result, Text (Line.Content_Length + 1 .. Text'Last));
      return To_String (Result);
   end Decorate_Line;

   function Record_Ending (Style : Format; Source_Terminator : Boolean := False) return String is
     (if Style.CRLF and then Style.Record_Terminator = ASCII.LF and then not Source_Terminator
      then ASCII.CR & ASCII.LF
      else String'(1 => Style.Record_Terminator));

   procedure Put_Selected_Line
     (Context     : in out Posix_Tools.Commands.Contexts.Context'Class;
      Label       : String;
      Line        : Unbounded_String;
      Line_Number : Positive;
      Column      : Positive;
      Style       : Format;
      Count_Output : access procedure (Count : Natural) := null;
      Highlight    : Boolean := False;
      Highlights : Highlight_Vectors.Vector := Highlight_Vectors.Empty_Vector;
      Byte_Offset : Natural := 0;
      Source_Terminator : Boolean := False)
   is
      Prefix : Unbounded_String;
      Separator : constant String := To_String (Style.Match_Separator);
   begin
      if Style.Prefix_Name then
         Append
           (Prefix,
            Decorate_Path (Label, Style, Line_Number, Column));
         Append (Prefix, (if Style.Null_Pathnames then String'(1 => ASCII.NUL) else Separator));
      end if;
      if Style.Show_Line_Number then
         Append
           (Prefix,
            Decorate_Field
              (Positive_Image (Line_Number), Style, Posix_Tools.Commands.Rg.Colors.Line_Role));
         Append (Prefix, Separator);
      end if;
      if Style.Show_Column then
         Append
           (Prefix,
            Decorate_Field
              (Positive_Image (Column), Style, Posix_Tools.Commands.Rg.Colors.Column_Role));
         Append (Prefix, Separator);
      end if;
      if Style.Show_Byte_Offset then
         Append
           (Prefix,
            Decorate_Field
              (Natural_Image (Byte_Offset), Style, Posix_Tools.Commands.Rg.Colors.Column_Role));
         Append (Prefix, Separator);
      end if;

      declare
         Line_Content : constant Prepared_Line := Prepare_Line (To_String (Line), Style, Context_Line => False);
         Ending : constant String := Record_Ending (Style, Source_Terminator and then not Line_Content.Was_Limited);
         Output : constant String :=
           To_String (Prefix) & Decorate_Line (Line_Content, Style, Highlight, Highlights) & Ending;
      begin
         Context.Put (Output);
         if Count_Output /= null then
            Count_Output
              ((if Style.Prefix_Name then Label'Length + Separator'Length else 0)
               + (if Style.Show_Line_Number
                  then Positive_Image (Line_Number)'Length + Separator'Length else 0)
               + (if Style.Show_Column then Positive_Image (Column)'Length + Separator'Length else 0)
               + (if Style.Show_Byte_Offset then Natural_Image (Byte_Offset)'Length + Separator'Length else 0)
               + Length (Line_Content.Text) + Ending'Length);
         end if;
      end;
   end Put_Selected_Line;

   procedure Put_Context_Line
     (Context     : in out Posix_Tools.Commands.Contexts.Context'Class;
      Label       : String;
      Line        : Unbounded_String;
      Line_Number : Positive;
      Style       : Format;
      Count_Output : access procedure (Count : Natural) := null;
      Byte_Offset : Natural := 0;
      Source_Terminator : Boolean := False)
   is
      Prefix : Unbounded_String;
      Separator : constant String := To_String (Style.Context_Field_Separator);
   begin
      if Style.Prefix_Name then
         Append
           (Prefix,
            Decorate_Path (Label, Style, Line_Number, 1));
         Append (Prefix, (if Style.Null_Pathnames then String'(1 => ASCII.NUL) else Separator));
      end if;
      if Style.Show_Line_Number then
         Append
           (Prefix,
            Decorate_Field
              (Positive_Image (Line_Number), Style, Posix_Tools.Commands.Rg.Colors.Line_Role));
         Append (Prefix, Separator);
      end if;
      if Style.Show_Byte_Offset then
         Append
           (Prefix,
            Decorate_Field
              (Natural_Image (Byte_Offset), Style, Posix_Tools.Commands.Rg.Colors.Column_Role));
         Append (Prefix, Separator);
      end if;

      declare
         Line_Content : constant Prepared_Line := Prepare_Line (To_String (Line), Style, Context_Line => True);
         Ending : constant String := Record_Ending (Style, Source_Terminator and then not Line_Content.Was_Limited);
         Output : constant String := To_String (Prefix) & To_String (Line_Content.Text) & Ending;
      begin
         Context.Put (Output);
         if Count_Output /= null then
            Count_Output
              ((if Style.Prefix_Name then Label'Length + Separator'Length else 0)
               + (if Style.Show_Line_Number
                  then Positive_Image (Line_Number)'Length + Separator'Length else 0)
               + (if Style.Show_Byte_Offset then Natural_Image (Byte_Offset)'Length + Separator'Length else 0)
               + Length (Line_Content.Text) + Ending'Length);
         end if;
      end;
   end Put_Context_Line;

   procedure Put_Context_Separator
     (Context   : in out Posix_Tools.Commands.Contexts.Context'Class;
      Separator : String;
      Terminator : Character;
      Count_Output : access procedure (Count : Natural) := null;
      Style        : Format := (others => <>)) is
   begin
      Context.Put
        ((if Color_Output_Enabled (Style)
          then Escape & "0m" & Escape & "36m" & Separator & Reset
          else Separator)
         & (if Terminator = Style.Record_Terminator then Record_Ending (Style) else String'(1 => Terminator)));
      if Count_Output /= null then
         Count_Output
           (Separator'Length
            + (if Terminator = Style.Record_Terminator then Record_Ending (Style)'Length else 1));
      end if;
   end Put_Context_Separator;

   procedure Put_Count
     (Context     : in out Posix_Tools.Commands.Contexts.Context'Class;
      Label       : String;
      Count       : Natural;
      Style       : Format) is
   begin
      Context.Put
        ((if Style.Prefix_Name
          then Decorate_Path (Label, Style)
            & (if Style.Null_Pathnames
               then String'(1 => ASCII.NUL)
               else To_String (Style.Match_Separator))
          else "")
         & Natural_Image (Count) & Record_Ending (Style));
   end Put_Count;

   procedure Put_Heading
     (Context      : in out Posix_Tools.Commands.Contexts.Context'Class;
      Label        : String;
      Style        : Format;
      Count_Output : access procedure (Count : Natural) := null)
   is
      Output : constant String :=
        Decorate_Path (Label, Style)
        & (if Style.Null_Pathnames
           then String'(1 => ASCII.NUL)
           else Record_Ending (Style));
   begin
      Context.Put (Output);
      if Count_Output /= null then
         Count_Output (Label'Length + (if Style.Null_Pathnames then 1 else Record_Ending (Style)'Length));
      end if;
   end Put_Heading;

   procedure Put_Path
     (Context : in out Posix_Tools.Commands.Contexts.Context'Class;
      Label   : String;
      Terminator : Character := ASCII.LF;
      Style      : Format := (others => <>)) is
   begin
      if Style.Suppress_Output then
         return;
      end if;
      Context.Put
        (Decorate_Path (Label, Style)
         & (if Terminator = Style.Record_Terminator then Record_Ending (Style) else String'(1 => Terminator)));
   end Put_Path;
end Posix_Tools.Commands.Rg.Rendering;
