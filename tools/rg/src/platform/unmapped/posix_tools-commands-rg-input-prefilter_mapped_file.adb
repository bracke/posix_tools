--  Where the runtime has no System.Mmap (GNAT's macOS runtime), mapping is
--  never applicable: the caller reads the file in order, with the same results.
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
   pragma Unreferenced (Name, Encoding, Match_Chunk, Cancel);
begin
   Nul_Offset := No_Nul_Byte;
   Bytes_Read := 0;
   Outcome := Prefilter_Not_Applicable;
end Prefilter_Mapped_File;
