# The end of the demo: into the picture, two clicks in the app on the stage, and out again.
read -r sx sy sw sh < <("$P" status | sed 's/.*"stage":{[^}]*"height":\([0-9]*\),"width":\([0-9]*\),"x":\(-*[0-9]*\),"y":\(-*[0-9]*\)}.*/\3 \4 \2 \1/')
$hands into "$pid" More "$sx" "$sy" "$sw" "$sh" 1.6; sleep .4
$hands click; sleep .5; $hands click; sleep .7
$hands by -560 120 1.4
