with System;

--  Platform adapter for bounded byte-subsequence search.
package Posix_Tools.Commands.Rg.Native_Search is
   function Find
     (Block         : System.Address;
      Block_Size    : Natural;
      Needle        : System.Address;
      Needle_Size   : Natural;
      Anchor_Value  : Character;
      Anchor_Offset : Natural) return System.Address;
   --  Return the first matching address or System.Null_Address. Anchor_Value
   --  is Needle (Anchor_Offset) and lets portable implementations retain a
   --  SIMD-dispatched single-byte prefilter.

   function Find_Last
     (Block      : System.Address;
      Block_Size : Natural;
      Value      : Character) return System.Address;
   --  Return the last matching byte address or System.Null_Address.

   function Contains_ASCII_Run
     (Block       : System.Address;
      Block_Size  : Natural;
      Low         : Character;
      High        : Character;
      Minimum     : Positive) return Boolean
     with Pre => Block_Size > 0;
   --  Test for Minimum consecutive bytes in Low .. High. Optimised platform
   --  bodies may use native vector instructions; all bodies are exact.

end Posix_Tools.Commands.Rg.Native_Search;
