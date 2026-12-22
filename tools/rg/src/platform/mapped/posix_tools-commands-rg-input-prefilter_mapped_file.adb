pragma Warnings (Off);
with System.Mmap;
pragma Warnings (On);
with System.Multiprocessors;

--  Scan a regular file through a read-only memory mapping (System.Mmap),
--  splitting a large one across workers. Not applicable when the file cannot
--  be mapped or is larger than the mapping limit.
separate (Posix_Tools.Commands.Rg.Input)
procedure Prefilter_Mapped_File
  (Name        : String;
   Encoding    : Encoding_Mode;
   Match_Chunk : Chunk_Match_Callback;
   Cancel      : Scan_Abort_Callback;
   Nul_Offset  : out Natural;
   Bytes_Read  : out Natural;
   Outcome     : out Prefilter_Outcome)
is
   use type System.Address;
   use type System.Mmap.File_Size;
   use type System.Mmap.Mapped_File;
   use type System.Storage_Elements.Storage_Offset;

   Maximum_Mapped_Bytes : constant Natural := 512 * 1024 * 1024;
   Parallel_Scan_Threshold : constant Natural := 32 * 1024 * 1024;
   Minimum_Bytes_Per_Worker : constant Natural := 16 * 1024 * 1024;
   File                 : System.Mmap.Mapped_File := System.Mmap.Invalid_Mapped_File;
   Content              : System.Mmap.Str_Access := null;
   Size                 : Natural := 0;
   Callback_Started     : Boolean := False;

   procedure Release;

   procedure Release is
   begin
      if File /= System.Mmap.Invalid_Mapped_File then
         System.Mmap.Close (File);
      end if;
   exception
      when others =>
         --  intentional terminal exception barrier
         null;
   end Release;
begin
   Nul_Offset := No_Nul_Byte;
   Bytes_Read := 0;
   Outcome := Prefilter_Not_Applicable;
   File := System.Mmap.Open_Read_No_Exception (Name);
   if File = System.Mmap.Invalid_Mapped_File
     or else not System.Mmap.Is_Mmapped (File)
     or else System.Mmap.Length (File) > System.Mmap.File_Size (Maximum_Mapped_Bytes)
   then
      Release;
      return;
   end if;

   System.Mmap.Read (File);
   Size := Natural (System.Mmap.Last (File));
   Bytes_Read := Size;
   if Size = 0 then
      Outcome := Prefilter_No_Candidate;
      Release;
      return;
   end if;
   Content := System.Mmap.Data (File);

   declare
      Prefix       : Prefix_Array := [others => 0];
      Prefix_Count : constant Natural := Natural'Min (Prefix'Length, Size);
   begin
      for Index in 1 .. Prefix_Count loop
         Prefix (Index) := Ada.Streams.Stream_Element (Character'Pos (Content (Index)));
      end loop;
      if Encoding_Has_Structural_Nuls (Encoding, Prefix, Prefix_Count) then
         Release;
         return;
      end if;
   end;

   declare
      Available_CPUs : constant Natural := Natural (System.Multiprocessors.Number_Of_CPUs);
      Worker_Count   : constant Positive :=
        (if Size < Parallel_Scan_Threshold
         then 1
         else Positive'Max
           (1,
            Positive'Min
              (4,
               Positive'Min
                 (Positive'Max (1, Available_CPUs),
                  Positive'Max (1, Size / Minimum_Bytes_Per_Worker)))));
   begin
      if Worker_Count = 1 then
         declare
            Position : Natural := 1;
         begin
            while Position <= Size loop
               if Cancel /= null and then Cancel.all then
                  Outcome := Prefilter_Aborted;
                  Release;
                  return;
               end if;
               declare
                  Count : constant Natural := Natural'Min (Natural (Buffer_Length), Size - Position + 1);
                  Found : constant System.Address :=
                    C_Memchr (Content (Position)'Address, 0, Interfaces.C.size_t (Count));
               begin
                  if Found /= System.Null_Address then
                     Nul_Offset := Position - 1 + Natural (Found - Content (Position)'Address);
                     Outcome := Prefilter_No_Candidate;
                     Release;
                     return;
                  end if;
                  Position := Position + Count;
               end;
            end loop;
         end;
      else
         declare
            type Offset_Array is array (Positive range <>) of Natural;
            Offsets : Offset_Array (1 .. Worker_Count) := [others => No_Nul_Byte];

            task type Scan_Worker is
               entry Start (Index, First, Last : Positive);
               entry Finish;
            end Scan_Worker;

            task body Scan_Worker is
               Worker_Index : Positive;
               Range_First  : Positive;
               Range_Last   : Positive;
            begin
               accept Start (Index, First, Last : Positive) do
                  Worker_Index := Index;
                  Range_First := First;
                  Range_Last := Last;
               end Start;
               declare
                  Found : constant System.Address :=
                    C_Memchr
                      (Content (Range_First)'Address,
                       0,
                       Interfaces.C.size_t (Range_Last - Range_First + 1));
               begin
                  if Found /= System.Null_Address then
                     Offsets (Worker_Index) :=
                       Range_First - 1 + Natural (Found - Content (Range_First)'Address);
                  end if;
               end;
               accept Finish;
            end Scan_Worker;

            type Worker_Array is array (Positive range <>) of Scan_Worker;
            Workers : Worker_Array (1 .. Worker_Count);
         begin
            if Cancel /= null and then Cancel.all then
               Outcome := Prefilter_Aborted;
               Release;
               return;
            end if;
            for Index in Workers'Range loop
               declare
                  Quotient  : constant Natural := Size / Worker_Count;
                  Remainder : constant Natural := Size mod Worker_Count;
                  First     : constant Positive :=
                    1 + (Index - 1) * Quotient + Natural'Min (Index - 1, Remainder);
                  Last      : constant Positive :=
                    Index * Quotient + Natural'Min (Index, Remainder);
               begin
                  Workers (Index).Start (Index, First, Last);
               end;
            end loop;
            for Worker of Workers loop
               Worker.Finish;
            end loop;
            if Cancel /= null and then Cancel.all then
               Outcome := Prefilter_Aborted;
               Release;
               return;
            end if;
            for Offset of Offsets loop
               if Offset < Nul_Offset then
                  Nul_Offset := Offset;
               end if;
            end loop;
            if Nul_Offset /= No_Nul_Byte then
               Outcome := Prefilter_No_Candidate;
               Release;
               return;
            end if;
         end;
      end if;
   end;

   declare
      Position : Natural := 1;
   begin
      while Position <= Size loop
         if Cancel /= null and then Cancel.all then
            Outcome := Prefilter_Aborted;
            Release;
            return;
         end if;
         declare
            Count : constant Natural := Natural'Min (Natural (Buffer_Length), Size - Position + 1);
            Data  : Ada.Streams.Stream_Element_Array
              (1 .. Ada.Streams.Stream_Element_Offset (Count));
            for Data'Address use Content (Position)'Address;
            pragma Import (Ada, Data);
         begin
            Callback_Started := True;
            if Match_Chunk (Data) then
               Outcome := Prefilter_Candidate;
               Release;
               return;
            end if;
            Position := Position + Count;
         end;
      end loop;
   end;
   Outcome := Prefilter_No_Candidate;
   Release;
exception
   when others =>
      --  intentional terminal exception barrier
      Release;
      Outcome :=
        (if Callback_Started then Prefilter_Read_Failed else Prefilter_Not_Applicable);
end Prefilter_Mapped_File;
