with Ada.Strings.Unbounded;

--  Bounded native decompression adapter for --search-zip.
package Posix_Tools.Host_Adapters.Compressed is
   type Compression_Kind is
     (Uncompressed, Gzip, Bzip2, Xz, Zstandard, Lz4, Lzma, Brotli);

   function Kind (Path : String) return Compression_Kind;

   procedure Decode
     (Input_Path  : String;
      Output_Path : String;
      Format      : Compression_Kind;
      Success     : out Boolean;
      Diagnostic  : out Ada.Strings.Unbounded.Unbounded_String)
     with Pre => Format /= Uncompressed;
end Posix_Tools.Host_Adapters.Compressed;
