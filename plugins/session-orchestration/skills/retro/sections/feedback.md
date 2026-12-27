# Section: feedback

## Gather

Project scope, `cases --project ROOT > cases.tsv` (the open cases; `changed`: the file a case names changed since it was
last seen, so read that change first: fixed, and the case is marked so, or not, and it stays); plugin scope, `feedback sync`
(sent cases whose PR merged or issue closed become `fixed`), then `feedback list --plugin` and `feedback list --all --plugin` (the cases last run filed or named, and whether they are `fixed` now).

## Measure

Project scope: group this project's cases (friction from its hosts, sign-ins, docs and scripts) into patterns (the
same cause, place or fix; one case seen ≥2× is a pattern of its own) and propose one project fix per pattern (a doc,
script or setting), naming its case files; the followups session applies the approved ones and marks those cases
fixed. Plugin scope: the open cases, most seen first, and for each case last run filed or named, landed (`fixed`) or
not.
