with Posix_Tools.Commands.Rg.Encodings.Data;

package body Posix_Tools.Commands.Rg.Encodings is
   use Posix_Tools.Commands.Rg.Encodings.Data;
   use type Ada.Streams.Stream_Element;

   function Resolve_Label
     (Label : String; Mode : out Encoding_Mode) return Boolean
   is
      First : Integer := Label'First;
      Last  : Integer := Label'Last;
      Lower : String := Label;
   begin
      Mode := Automatic_Encoding;
      while First <= Last and then Label (First) in ASCII.HT | ASCII.LF | ASCII.FF | ASCII.CR | ' ' loop
         First := First + 1;
      end loop;
      while Last >= First and then Label (Last) in ASCII.HT | ASCII.LF | ASCII.FF | ASCII.CR | ' ' loop
         Last := Last - 1;
      end loop;
      if First > Last then
         return False;
      end if;
      for Item of Lower loop
         if Item in 'A' .. 'Z' then
            Item := Character'Val (Character'Pos (Item) + 32);
         end if;
      end loop;
      declare
         Value : constant String := Lower (First .. Last);
      begin
         if Value = "auto" then
            return True;
         elsif Value = "none" then
            Mode := No_Encoding;
            return True;
         else
            return Data.Resolve_Label (Value, Mode);
         end if;
      end;
   end Resolve_Label;

   function Decode_Single_Byte
     (Kind : Single_Byte_Kind; Value : Ada.Streams.Stream_Element) return Code_Point
   is
   begin
      if Value < 16#80# then
         return Code_Point (Value);
      end if;
      declare
         Index : constant Natural := Natural (Value) - 16#80#;
      begin
         case Kind is
            when IBM866_Kind => return IBM866_Table (Index);
            when ISO_8859_2_Kind => return ISO_8859_2_Table (Index);
            when ISO_8859_3_Kind => return ISO_8859_3_Table (Index);
            when ISO_8859_4_Kind => return ISO_8859_4_Table (Index);
            when ISO_8859_5_Kind => return ISO_8859_5_Table (Index);
            when ISO_8859_6_Kind => return ISO_8859_6_Table (Index);
            when ISO_8859_7_Kind => return ISO_8859_7_Table (Index);
            when ISO_8859_8_Kind => return ISO_8859_8_Table (Index);
            when ISO_8859_10_Kind => return ISO_8859_10_Table (Index);
            when ISO_8859_13_Kind => return ISO_8859_13_Table (Index);
            when ISO_8859_14_Kind => return ISO_8859_14_Table (Index);
            when ISO_8859_15_Kind => return ISO_8859_15_Table (Index);
            when ISO_8859_16_Kind => return ISO_8859_16_Table (Index);
            when KOI8_R_Kind => return KOI8_R_Table (Index);
            when KOI8_U_Kind => return KOI8_U_Table (Index);
            when Macintosh_Kind => return Macintosh_Table (Index);
            when Windows_874_Kind => return Windows_874_Table (Index);
            when Windows_1250_Kind => return Windows_1250_Table (Index);
            when Windows_1251_Kind => return Windows_1251_Table (Index);
            when Windows_1252_Kind => return Windows_1252_Table (Index);
            when Windows_1253_Kind => return Windows_1253_Table (Index);
            when Windows_1254_Kind => return Windows_1254_Table (Index);
            when Windows_1255_Kind => return Windows_1255_Table (Index);
            when Windows_1256_Kind => return Windows_1256_Table (Index);
            when Windows_1257_Kind => return Windows_1257_Table (Index);
            when Windows_1258_Kind => return Windows_1258_Table (Index);
            when X_Mac_Cyrillic_Kind => return X_Mac_Cyrillic_Table (Index);
         end case;
      end;
   end Decode_Single_Byte;

   function Decode_Big5 (Pointer : Natural) return Code_Point is
     (if Pointer in Big5_Table'Range then Big5_Table (Pointer) else Invalid_Code_Point);

   function Decode_EUC_KR (Pointer : Natural) return Code_Point is
     (if Pointer in EUC_KR_Table'Range then EUC_KR_Table (Pointer) else Invalid_Code_Point);

   function Decode_GB18030_Two_Byte (Pointer : Natural) return Code_Point is
     (if Pointer in GB18030_Table'Range then GB18030_Table (Pointer) else Invalid_Code_Point);

   function Decode_JIS0208 (Pointer : Natural) return Code_Point is
     (if Pointer in JIS0208_Table'Range then JIS0208_Table (Pointer) else Invalid_Code_Point);

   function Decode_JIS0212 (Pointer : Natural) return Code_Point is
     (if Pointer in JIS0212_Table'Range then JIS0212_Table (Pointer) else Invalid_Code_Point);

   function Decode_GB18030_Range (Pointer : Natural) return Code_Point is
      Low  : Natural := GB18030_Range_Pointers'First;
      High : Natural := GB18030_Range_Pointers'Last;
   begin
      if Pointer > 1_237_575 then
         return Invalid_Code_Point;
      elsif Pointer >= 189_000 then
         return Code_Point (Pointer - 189_000 + 16#10000#);
      elsif Pointer > 39_419 then
         return Invalid_Code_Point;
      end if;
      while Low < High loop
         declare
            Middle : constant Natural := (Low + High + 1) / 2;
         begin
            if Natural (GB18030_Range_Pointers (Middle)) <= Pointer then
               Low := Middle;
            else
               High := Middle - 1;
            end if;
         end;
      end loop;
      return GB18030_Range_Code_Points (Low)
        + Code_Point (Pointer - Natural (GB18030_Range_Pointers (Low)));
   end Decode_GB18030_Range;

end Posix_Tools.Commands.Rg.Encodings;
