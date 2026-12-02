package body Posix_Tools.Commands.Rg.Generation is
   LF : constant Character := ASCII.LF;

   --  Keep one canonical option word list for all generated completions. The
   --  command parser remains authoritative for validation and diagnostics.
   Options : constant String :=
     "--help --version --fixed-strings --ignore-case --case-sensitive --smart-case "
     & "--word-regexp --line-regexp --regexp --file --glob --iglob --type --type-not "
     & "--type-list --type-add --type-clear --files --hidden --no-hidden --no-ignore "
     & "--no-ignore-vcs --no-ignore-parent --ignore-file --follow --one-file-system "
     & "--max-depth --max-filesize --threads --sort --sortr --invert-match --max-count "
     & "--multiline --multiline-dotall --text --binary --null-data --encoding --count "
     & "--count-matches --files-with-matches --files-without-match --only-matching "
     & "--quiet --line-number --no-line-number --with-filename --no-filename --column "
     & "--byte-offset --heading --no-heading --context --before-context --after-context "
     & "--context-separator --color --colors --json --null --replace --stats --debug "
     & "--trace --pre --pre-glob --generate";

   procedure Write
     (Context : in out Posix_Tools.Commands.Contexts.Context'Class;
      Kind    : Posix_Tools.Commands.Rg.Options.Generation_Kind) is
   begin
      case Kind is
         when Posix_Tools.Commands.Rg.Options.Man_Page =>
            Context.Put
              (".TH RG 1" & LF
               & ".SH NAME" & LF & "rg \- recursively search files with regular expressions" & LF
               & ".SH SYNOPSIS" & LF & ".B rg" & LF & "[OPTIONS] PATTERN [PATH ...]" & LF
               & ".SH DESCRIPTION" & LF
               & "rg searches files using the native Ada regexp engine and Version.Ignore rules." & LF
               & ".SH OPTIONS" & LF
               & ".TP" & LF & ".B \-F, \-\-fixed\-strings" & LF & "Treat patterns as literals." & LF
               & ".TP" & LF & ".B \-i, \-\-ignore\-case" & LF & "Search case insensitively." & LF
               & ".TP" & LF & ".B \-g, \-\-glob GLOB" & LF & "Include or exclude paths by glob." & LF
               & ".TP" & LF & ".B \-j, \-\-threads NUM" & LF & "Set the native Ada worker count." & LF
               & ".TP" & LF & ".B \-h, \-\-help" & LF & "Show the complete command help." & LF
               & ".SH EXIT STATUS" & LF & "0 for a match, 1 for no match, and 2 for an error." & LF);
         when Posix_Tools.Commands.Rg.Options.Bash_Completion =>
            Context.Put
              ("_rg() {" & LF
               & "  COMPREPLY=( $(compgen -W '" & Options
               & "' -- ""${COMP_WORDS[COMP_CWORD]}"") )" & LF
               & "}" & LF & "complete -F _rg rg" & LF);
         when Posix_Tools.Commands.Rg.Options.Zsh_Completion =>
            Context.Put
              ("#compdef rg" & LF & "_arguments '*: :->args'" & LF
               & "if [[ $state = args ]]; then" & LF
               & "  compadd -- " & Options & LF & "  _files" & LF & "fi" & LF);
         when Posix_Tools.Commands.Rg.Options.Fish_Completion =>
            Context.Put
              ("complete -c rg -f" & LF
               & "complete -c rg -a '" & Options & "'" & LF
               & "complete -c rg -a '(__fish_complete_path)'" & LF);
         when Posix_Tools.Commands.Rg.Options.PowerShell_Completion =>
            Context.Put
              ("Register-ArgumentCompleter -Native -CommandName rg -ScriptBlock {" & LF
               & "  param($wordToComplete)" & LF
               & "  '" & Options
               & "'.Split(' ') | Where-Object { $_ -like ""$wordToComplete*"" } |" & LF
               & "    ForEach-Object { [System.Management.Automation.CompletionResult]::new($_) }" & LF
               & "}" & LF);
         when Posix_Tools.Commands.Rg.Options.No_Generation =>
            null;
      end case;
   end Write;
end Posix_Tools.Commands.Rg.Generation;
