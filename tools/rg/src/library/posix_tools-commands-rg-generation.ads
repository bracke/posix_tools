with Posix_Tools.Commands.Contexts;
with Posix_Tools.Commands.Rg.Options;

--  Runtime documentation and shell-completion generation for rg.
package Posix_Tools.Commands.Rg.Generation is
   procedure Write
     (Context : in out Posix_Tools.Commands.Contexts.Context'Class;
      Kind    : Posix_Tools.Commands.Rg.Options.Generation_Kind);
end Posix_Tools.Commands.Rg.Generation;
