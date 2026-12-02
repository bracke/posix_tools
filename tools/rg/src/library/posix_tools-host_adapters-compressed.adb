with Ada.Characters.Handling;
with Ada.Streams;
with Ada.Streams.Stream_IO;
with Interfaces;
with Posix_Tools.Host_Adapters.File_System;
with Zlib;

package body Posix_Tools.Host_Adapters.Compressed is
   use Ada.Strings.Unbounded;
   use type Ada.Streams.Stream_Element_Offset;
   use type Ada.Streams.Stream_Element;
   use type Interfaces.Unsigned_64;
   use type Zlib.Status_Code;

   Maximum_Compressed_Bytes : constant Natural := 1_073_741_824;
   Maximum_Decoded_Bytes    : constant Interfaces.Unsigned_64 := 1_073_741_824;

   function Ends_With (Value, Suffix : String) return Boolean is
     (Value'Length >= Suffix'Length
      and then Value (Value'Last - Suffix'Length + 1 .. Value'Last) = Suffix);

   function Kind (Path : String) return Compression_Kind is
      Lower : constant String := Ada.Characters.Handling.To_Lower (Path);
      package IO renames Ada.Streams.Stream_IO;
      File   : IO.File_Type;
      Data   : Ada.Streams.Stream_Element_Array (1 .. 6);
      Last   : Ada.Streams.Stream_Element_Offset;
   begin
      IO.Open (File, IO.In_File, Path);
      IO.Read (File, Data, Last);
      IO.Close (File);
      if Last >= 2 and then Data (1) = 16#1F# and then Data (2) = 16#8B# then
         return Gzip;
      elsif Last >= 3 and then Data (1) = Character'Pos ('B')
        and then Data (2) = Character'Pos ('Z') and then Data (3) = Character'Pos ('h')
      then
         return Bzip2;
      elsif Last >= 6 and then Data (1) = 16#FD# and then Data (2) = 16#37#
        and then Data (3) = 16#7A# and then Data (4) = 16#58#
        and then Data (5) = 16#5A# and then Data (6) = 16#00#
      then
         return Xz;
      elsif Last >= 4 and then Data (1) = 16#28# and then Data (2) = 16#B5#
        and then Data (3) = 16#2F# and then Data (4) = 16#FD#
      then
         return Zstandard;
      elsif Last >= 4 and then Data (1) = 16#04# and then Data (2) = 16#22#
        and then Data (3) = 16#4D# and then Data (4) = 16#18#
      then
         return Lz4;
      elsif Ends_With (Lower, ".br") then
         return Brotli;
      elsif Ends_With (Lower, ".lzma") then
         return Lzma;
      else
         return Uncompressed;
      end if;
   exception
      when others =>
         --  intentional terminal exception barrier
         return Uncompressed;
   end Kind;

   procedure Decode
     (Input_Path  : String;
      Output_Path : String;
      Format      : Compression_Kind;
      Success     : out Boolean;
      Diagnostic  : out Unbounded_String)
   is
      package IO renames Ada.Streams.Stream_IO;
      Output       : IO.File_Type;
      Status       : Zlib.Status_Code := Zlib.Invalid_Header;
      Decoded_Size : Interfaces.Unsigned_64 := 0;
      Written      : Interfaces.Unsigned_64 := 0;
      Too_Large    : Boolean := False;

      procedure Consume (Bytes : Zlib.Byte_Array; Continue : in out Boolean);
      procedure Inflate_Gzip;

      procedure Inflate_Gzip is
         Filter   : Zlib.Filter_Type;
         Input    : Ada.Streams.Stream_Element_Array (1 .. 64 * 1024);
         Buffer   : Ada.Streams.Stream_Element_Array (1 .. 64 * 1024);
         Last     : Ada.Streams.Stream_Element_Offset;
         Consumed : Ada.Streams.Stream_Element_Offset;
         Produced : Ada.Streams.Stream_Element_Offset;
         Position : Ada.Streams.Stream_Element_Offset;
         Source   : IO.File_Type;

         procedure Write_Produced;

         procedure Write_Produced is
            Count : constant Interfaces.Unsigned_64 :=
              (if Produced < Buffer'First
               then 0
               else Interfaces.Unsigned_64 (Produced - Buffer'First + 1));
         begin
            if Count = 0 then
               return;
            elsif Written + Count > Maximum_Decoded_Bytes then
               Too_Large := True;
            else
               IO.Write (Output, Buffer (Buffer'First .. Produced));
               Written := Written + Count;
            end if;
         end Write_Produced;
      begin
         IO.Open (Source, IO.In_File, Input_Path);
         IO.Create (Output, IO.Out_File, Output_Path);
         Zlib.Inflate_Init (Filter, Zlib.GZip);
         while not IO.End_Of_File (Source) and then not Too_Large loop
            IO.Read (Source, Input, Last);
            Position := Input'First;
            while Position <= Last and then not Too_Large loop
               Zlib.Translate
                 (Filter,
                  Input (Position .. Last),
                  Consumed,
                  Buffer,
                  Produced,
                  Zlib.No_Flush);
               Write_Produced;
               if Consumed >= Position then
                  Position := Consumed + 1;
               elsif Produced < Buffer'First then
                  raise Zlib.Zlib_Error;
               end if;
            end loop;
         end loop;
         IO.Close (Source);

         while not Too_Large and then not Zlib.Stream_End (Filter) loop
            Zlib.Flush (Filter, Buffer, Produced, Zlib.Finish);
            Write_Produced;
            if Produced < Buffer'First and then not Zlib.Stream_End (Filter) then
               raise Zlib.Zlib_Error;
            end if;
         end loop;
         Zlib.Close (Filter, Ignore_Error => Too_Large);
         IO.Close (Output);
         Status := Zlib.Ok;
      exception
         when others =>
            --  intentional terminal exception barrier
            if IO.Is_Open (Source) then
               IO.Close (Source);
            end if;
            if IO.Is_Open (Output) then
               IO.Close (Output);
            end if;
            if Zlib.Is_Open (Filter) then
               Zlib.Close (Filter, Ignore_Error => True);
            end if;
            raise;
      end Inflate_Gzip;

      procedure Consume (Bytes : Zlib.Byte_Array; Continue : in out Boolean) is
         Buffer : Ada.Streams.Stream_Element_Array
           (1 .. Ada.Streams.Stream_Element_Offset (Bytes'Length));
         Offset : Ada.Streams.Stream_Element_Offset := Buffer'First;
      begin
         if Written + Interfaces.Unsigned_64 (Bytes'Length) > Maximum_Decoded_Bytes then
            Too_Large := True;
            Continue := False;
            return;
         end if;
         for Item of Bytes loop
            Buffer (Offset) := Ada.Streams.Stream_Element (Item);
            Offset := Offset + 1;
         end loop;
         IO.Write (Output, Buffer);
         Written := Written + Interfaces.Unsigned_64 (Bytes'Length);
      exception
         when others =>
            --  intentional terminal exception barrier
            Continue := False;
            raise;
      end Consume;
   begin
      Success := False;
      Diagnostic := Null_Unbounded_String;
      if Format = Brotli then
         Diagnostic := To_Unbounded_String
           (Compression_Kind'Image (Format) & " decompression is unavailable in the native compression library");
         return;
      end if;

      if Posix_Tools.Host_Adapters.File_System.Size (Input_Path)
        > Long_Long_Integer (Maximum_Compressed_Bytes)
      then
         Diagnostic := To_Unbounded_String ("compressed input exceeds the 1 GiB safety limit");
         return;
      end if;

      if Format = Gzip then
         Inflate_Gzip;
      else
         IO.Create (Output, IO.Out_File, Output_Path);
         case Format is
            when Bzip2 =>
               Zlib.BZip2_File_To_Consumer
                 (Input_Path, Maximum_Compressed_Bytes, Consume'Access, Decoded_Size, Status);
            when Xz =>
               Zlib.XZ_File_To_Consumer
                 (Input_Path, Maximum_Compressed_Bytes, Consume'Access, Decoded_Size, Status);
            when Zstandard =>
               Zlib.Zstd_File_To_Consumer
                 (Input_Path, Maximum_Compressed_Bytes, Consume'Access, Decoded_Size, Status);
            when Lz4 =>
               Zlib.LZ4_File_To_Consumer
                 (Input_Path, Maximum_Compressed_Bytes,
                  Natural (Maximum_Decoded_Bytes), Consume'Access, Decoded_Size, Status);
            when Lzma =>
               Zlib.LZMA_Alone_File_To_Consumer
                 (Input_Path, Maximum_Compressed_Bytes,
                  Natural (Maximum_Decoded_Bytes), Consume'Access, Decoded_Size, Status);
            when others =>
               null;
         end case;
         IO.Close (Output);
      end if;

      if Too_Large then
         Diagnostic := To_Unbounded_String ("decoded input exceeds the 1 GiB safety limit");
      elsif Status /= Zlib.Ok then
         Diagnostic := To_Unbounded_String (Zlib.Status_Image (Status));
      else
         Success := True;
      end if;
   exception
      when others =>
         --  intentional terminal exception barrier
         if IO.Is_Open (Output) then
            IO.Close (Output);
         end if;
         Diagnostic := To_Unbounded_String ("compressed input could not be decoded");
         Success := False;
   end Decode;
end Posix_Tools.Host_Adapters.Compressed;
