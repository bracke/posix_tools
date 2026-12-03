with Ada.Characters.Handling;
with Ada.Containers.Vectors;
with Ada.Strings.Fixed;
with Ada.Strings.Unbounded;
with GNAT.SHA256;
with Project_Tools.Files;
with Project_Tools.JSON;
with Tooling_Checks;
with Tooling_Support;

package body Encoding_Data_Generator is
   use Ada.Strings.Unbounded;
   LF : constant Character := ASCII.LF;
   Unit_Name : constant String := "Posix_Tools.Commands.Rg.Encodings.Data";
   Output_Base : constant String := "tools/rg/generated/posix_tools-commands-rg-encodings-data";

   function Read_Pinned (Name, Digest : String) return String is
      Text : constant String := Project_Tools.Files.Read_Raw_File
        (Project_Tools.Files.Join (Tooling_Support.Root, "tools/rg/data/encoding/" & Name));
   begin
      if GNAT.SHA256.Digest (Text) /= Digest then
         Tooling_Checks.Fail ("encoding input differs from its pinned SHA-256: " & Name);
      end if;
      return Text;
   end Read_Pinned;

   function Image (Value : Long_Long_Integer) return String is
     (Ada.Strings.Fixed.Trim (Long_Long_Integer'Image (Value), Ada.Strings.Both));

   function Identifier (Text : String) return String is
      Result : String := Text;
   begin
      for Item of Result loop
         if Item = '-' then
            Item := '_';
         else
            Item := Ada.Characters.Handling.To_Upper (Item);
         end if;
      end loop;
      if Result = "MACINTOSH" then
         return "Macintosh";
      elsif Result'Length > 8 and then Result (Result'First .. Result'First + 7) = "WINDOWS_" then
         return "Windows" & Result (Result'First + 7 .. Result'Last);
      elsif Result = "X_MAC_CYRILLIC" then
         return "X_Mac_Cyrillic";
      elsif Result = "X_USER_DEFINED" then
         return "X_User_Defined";
      elsif Result = "REPLACEMENT" then
         return "Replacement";
      elsif Result = "BIG5" then
         return "Big5";
      elsif Result = "SHIFT_JIS" then
         return "Shift_JIS";
      end if;
      return Result;
   end Identifier;

   package Integers is new Ada.Containers.Vectors (Positive, Long_Long_Integer);
   package Name_Vectors is new Ada.Containers.Vectors (Positive, Unbounded_String);

   --  Index values have a deliberately narrow grammar: nested arrays of
   --  decimal code points and nulls. The source digest pins the full document.
   function Index_Values (Text : String) return Integers.Vector is
      Result : Integers.Vector;
      Position : Natural := Text'First;
   begin
      while Position <= Text'Last loop
         if Text (Position) in '[' | ']' | ',' | ' ' | ASCII.HT | ASCII.CR | LF then
            Position := Position + 1;
         elsif Text (Position) in '0' .. '9' then
            declare
               First : constant Natural := Position;
            begin
               while Position <= Text'Last and then Text (Position) in '0' .. '9' loop
                  Position := Position + 1;
               end loop;
               Result.Append (Long_Long_Integer'Value (Text (First .. Position - 1)));
            end;
         elsif Position + 3 <= Text'Last and then Text (Position .. Position + 3) = "null" then
            Result.Append (-1);
            Position := Position + 4;
         else
            Tooling_Checks.Fail ("invalid value in pinned encoding index");
         end if;
      end loop;
      return Result;
   end Index_Values;

   procedure Generate (Write_Files : Boolean) is
      Indexes : constant String := Read_Pinned
        ("indexes.json", "b7c8961095f0b4cae8f4a16a5011e7c84047a60c1277e28ee8df9e56074ee509");
      Labels : constant String := Read_Pinned
        ("encodings.json", "078212b3697f60b81225b6671bd9da2604497abff0aa8e96e4d46605c02ac9e7");
      Spec, Body_Text : Unbounded_String;
      Table_Count, Label_Count : Natural := 0;
      Callback_Failed : Boolean := False;

      procedure Spec_Line (Text : String := "") is
      begin
         Append (Spec, Text & LF);
      end Spec_Line;

      procedure Body_Line (Text : String := "") is
      begin
         Append (Body_Text, Text & LF);
      end Body_Line;

      procedure Table (Key : String; Part : Natural := 0) is
         Values : constant Integers.Vector := Index_Values
           (Project_Tools.JSON.Object_Field_Value (Indexes, Key));
         Count : constant Natural := Natural (Values.Length) / (if Part = 0 then 1 else 2);
         Name : constant String :=
           (if Part = 1 then "GB18030_Range_Pointers"
            elsif Part = 2 then "GB18030_Range_Code_Points"
            else Identifier (Key) & "_Table");
         Line : Unbounded_String := To_Unbounded_String ("      ");
         Written : Natural := 0;
      begin
         if Count = 0 then
            Tooling_Checks.Fail ("pinned encoding index missing: " & Key);
         end if;
         Spec_Line;
         Spec_Line ("   " & Name & " : constant Code_Point_Table (0 .. " & Image (Long_Long_Integer (Count - 1))
                    & ") :=");
         Spec_Line ("     [");
         for Index in Values.First_Index .. Values.Last_Index loop
            if Part = 0 or else Index mod 2 = Part mod 2 then
               declare
                  Value : constant String := Image (Values.Element (Index));
               begin
                  if Length (Line) + Value'Length + 2 > 110 then
                     Spec_Line (Ada.Strings.Fixed.Trim (To_String (Line), Ada.Strings.Right));
                     Line := To_Unbounded_String ("      ");
                  end if;
                  Written := Written + 1;
                  Append (Line, Value & (if Written = Count then "" else ", "));
               end;
            end if;
         end loop;
         Spec_Line (To_String (Line) & "];");
         Table_Count := Table_Count + 1;
      end Table;

      procedure Encoding_Group (Group : String) is
         Names : Name_Vectors.Vector;
         Next_Name : Positive := 1;

         procedure Collect_Name (Name : String) is
         begin
            Names.Append (To_Unbounded_String (Name));
         end Collect_Name;

         procedure Encoding (Raw : String) is
            Name : constant String := To_String (Names.Element (Next_Name));
            Mode : constant String :=
              (if Name = "ISO-8859-8-I" then "ISO_8859_8_Encoding" else Identifier (Name) & "_Encoding");
            Position : Natural := Raw'First;
            First_Label : Boolean := True;
         begin
            Body_Line ((if Label_Count = 0 then "      if Value in" else "      elsif Value in"));
            while Position <= Raw'Last loop
               if Raw (Position) /= '"' then
                  Position := Position + 1;
               else
                  declare
                     First : constant Natural := Position;
                  begin
                     Position := Position + 1;
                     while Position <= Raw'Last and then Raw (Position) /= '"' loop
                        Position := Position + 1;
                     end loop;
                     Body_Line ((if First_Label then "           " else "         | ") & Raw (First .. Position));
                     First_Label := False;
                     Label_Count := Label_Count + 1;
                     Position := Position + 1;
                  end;
               end if;
            end loop;
            if First_Label then
               Tooling_Checks.Fail ("pinned encoding labels missing for " & Name);
            end if;
            Body_Line ("      then");
            Body_Line ("         Mode := " & Mode & ";");
            Next_Name := Next_Name + 1;
         exception
            when others =>
               --  intentional terminal exception barrier
               --  JSON iteration consumes callback exceptions; report failure after iteration.
               Callback_Failed := True;
               raise;
         end Encoding;
      begin
         Project_Tools.JSON.For_Each_Array_Object_Field (Group, "name", Collect_Name'Access);
         Project_Tools.JSON.For_Each_Array_Object_Field (Group, "labels", Encoding'Access);
         if Next_Name /= Natural (Names.Length) + 1 then
            Tooling_Checks.Fail ("pinned encoding names and label arrays differ");
         end if;
      exception
         when others =>
            --  intentional terminal exception barrier
            --  JSON iteration consumes callback exceptions; report failure after iteration.
            Callback_Failed := True;
            raise;
      end Encoding_Group;

      procedure Emit (Extension : String; Content : Unbounded_String) is
         Path : constant String := Project_Tools.Files.Join (Tooling_Support.Root, Output_Base & Extension);
      begin
         if Write_Files then
            Project_Tools.Files.Write_Raw_File (Path, To_String (Content));
         elsif not Project_Tools.Files.File_Exists (Path)
           or else Project_Tools.Files.Read_Raw_File (Path) /= To_String (Content)
         then
            Tooling_Checks.Fail ("generated encoding data is stale; run posix_tools_tests generate-encoding-data");
         end if;
      end Emit;
   begin
      Spec_Line ("--  Generated by posix_tools_tests generate-encoding-data; do not edit.");
      Spec_Line ("--  WHATWG encoding revision 1d519bf8e5555cef64cf3a712485f41cd1a6a990.");
      Spec_Line ("private package " & Unit_Name & " is");
      Spec_Line ("   type Code_Point_Table is array (Natural range <>) of Code_Point;");
      Table ("ibm866");
      for Number in 2 .. 16 loop
         if Number not in 9 | 11 | 12 then
            Table ("iso-8859-" & Image (Long_Long_Integer (Number)));
         end if;
      end loop;
      Table ("koi8-r");
      Table ("koi8-u");
      Table ("macintosh");
      Table ("windows-874");
      for Number in 1250 .. 1258 loop
         Table ("windows-" & Image (Long_Long_Integer (Number)));
      end loop;
      Table ("x-mac-cyrillic");
      Table ("big5");
      Table ("euc-kr");
      Table ("gb18030");
      Table ("jis0208");
      Table ("jis0212");
      Table ("gb18030-ranges", Part => 1);
      Table ("gb18030-ranges", Part => 2);
      Spec_Line;
      Spec_Line ("   function Resolve_Label (Value : String; Mode : out Encoding_Mode) return Boolean;");
      Spec_Line ("end " & Unit_Name & ";");

      Body_Line ("--  Generated by posix_tools_tests generate-encoding-data; do not edit.");
      Body_Line ("package body " & Unit_Name & " is");
      Body_Line ("   function Resolve_Label (Value : String; Mode : out Encoding_Mode) return Boolean is");
      Body_Line ("   begin");
      Project_Tools.JSON.For_Each_Array_Object_Field (Labels, "encodings", Encoding_Group'Access);
      Body_Line ("      else");
      Body_Line ("         Mode := Automatic_Encoding;");
      Body_Line ("         return False;");
      Body_Line ("      end if;");
      Body_Line ("      return True;");
      Body_Line ("   end Resolve_Label;");
      Body_Line ("end " & Unit_Name & ";");
      if Callback_Failed or else Table_Count /= 34 or else Label_Count /= 228 then
         Tooling_Checks.Fail ("encoding generator did not cover all pinned tables and labels");
      end if;
      Emit (".ads", Spec);
      Emit (".adb", Body_Text);
   end Generate;

   procedure Write is
   begin
      Generate (Write_Files => True);
   end Write;

   procedure Check is
   begin
      Generate (Write_Files => False);
   end Check;
end Encoding_Data_Generator;
