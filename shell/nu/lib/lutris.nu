# the Lutris utility command set.
#
# Use to easily initiate lutris files.
def parse_card_from_name [] : string -> list {
    $in | parse -r '(card(\d*))'
}

def "lutris-init" [ 
    name: string,
    executable?: path,
    path?: path, 
    --card (-c): number = 0;
    --lutris_games_path (-l): string = "~/.local/share/lutris/games";
] {
    let cards: table<name: string, type: string, size: filesize, modified: datetime> = 
        | ls /dev/dri 
        | where { | element | 
                  | $element.name
                  | parse_card_from_name
                  | is-not-empty };

    mut chosen_card = do { 
        let primary_card = 
            | $cards 
            | where { | card_entry | do {
                let card_number = ($card_entry.name | parse_card_from_name | $in.capture1 | first | into int);
                $card_number == $card
              }} | first
        
        if ($primary_card == null) {
            $cards | first | $in.name
        } else $primary_card.name | path basename
    }

    let working_path: path = if $path == null {
        pwd
    } else $path;

    print $"Creating a new (ansi yellow)Lutris(ansi reset) configuration in path '(ansi yellow)($lutris_games_path)(ansi reset)'." ;
    let true_executable: string = do {
        if ($executable == null) { 
            let all_executables: list<path> = $"($working_path)/*.exe" | glob $in;
            if ($all_executables | is-not-empty) {
                print $"(ansi red_bold)Multiple(ansi reset) executables found in '(ansi red)($working_path)(ansi reset)'." ;
                let result = $all_executables | input list "What is the primary executable?";
                if ($result == null) { exit 1 };
                $result
            }
        } else $executable;
    };

    let out = |
    {
        game: {
            arch: "auto",
            exe: (($true_executable | path expand) | into string),
            working_dir: $working_path,
        }
        system: {
            gpu: $"($chosen_card)",
        }
        wine: {
            version: "Proton - Experimental"
        }
    }

    $out | to yaml | save ([[ parent stem extension ]; [$lutris_games_path $"($name)-(date now | into int)" "yml"]] | path join | first)
}
