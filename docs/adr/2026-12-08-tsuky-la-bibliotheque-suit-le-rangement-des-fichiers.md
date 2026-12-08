# La bibliothèque suit le découpage que ses fichiers disent, sans le demander à MediaHub

- **Statut :** accepté. Couvert par les tests du serveur ; **pas encore vérifié sur la vraie
  bibliothèque**.
- **Date :** 2026-12-08
- **Portée :** nouveaux `episodeorder/deduce.go` (règle, sans réseau) et `episodeorder/deduce_tmdb.go`
  (`FromFiles`), `episodeorder/episodeorder.go` (`SourceFiles`, priorité dans `Set`), nouveau
  `indexer/episode_order_files.go` (`ReconcileEpisodeOrdersAsync`), `indexer/episode_order_refresh.go`
  (`showEpisodes`, `reenrichEpisodes`), `indexer/indexer.go` (fin du scan complet, en tâche de
  fond) et `indexer/monitor.go` (`processScannedMedia`, la file d'après-scan des dossiers
  surveillés). Pas depuis le scan d'un dossier lui-même : une tâche lancée là survivait aux tests
  qui réinitialisent la base (`go test -race` en CI). Complète l'ADR 2026-12-08-tsuky-decoupage-des-saisons-choisi-par-mediahub.

## Contexte

Avec l'ADR précédente, la bibliothèque apprenait le découpage d'une série par MediaHub : sa
disponibilité, lue en ouvrant la fiche, ou le webhook de sorraa. Si MediaHub ne le donnait pas
(ancienne version, injoignable, tag Docker resté en arrière), les fichiers `S02E01` à `S02E09` de
Blue Box restaient « Épisode N », sans fiche. Or ces fichiers disent eux-mêmes comment ils sont
rangés : la diffusion TMDB n'a pas de saison 2, mais le groupe « Seasons » (25 + 12) en a une.
Le propriétaire de la bibliothèque attend qu'Onyx comprenne son rangement.

## Décision

- **Les fichiers tranchent.** Après chaque scan de séries, Onyx regarde les séries dont un
  épisode n'a pas de fiche TMDB. Il choisit, parmi l'ordre actuel, la diffusion et les groupes
  d'épisodes TMDB de la série, celui qui relie le plus de fichiers à un épisode de la diffusion
  (`BestOrder`). L'ordre actuel ne change que si un autre en relie strictement plus. Entre deux
  groupes qui en relient autant, l'ordre de préférence de MediaHub décide : « Seasons », puis
  Digital, puis Production, puis les autres, parmi les 12 premiers.
- **Un ordre déduit des fichiers passe avant les annonces.** Il est enregistré avec la source
  `files`. Ni MediaHub ni le gestionnaire ne le remplacent ensuite ; seul un nouveau rangement des
  fichiers le fait. Des fichiers rangés dans la diffusion gardent une ligne à groupe vide, sinon
  la prochaine disponibilité remettrait un groupe.
- **Quand les fichiers ne tranchent pas, rien ne change.** La seule saison 1 de Blue Box va aussi
  bien à la diffusion qu'au groupe : l'ordre annoncé par MediaHub, s'il y en a un, reste.
- **Relecture.** Un nouvel ordre fait relire chez TMDB tous les épisodes de la série. Un ordre
  inchangé fait relire les seuls épisodes sans fiche, indexés avant que l'ordre ne soit connu.
- **Coût borné.** Seules les séries ayant un épisode sans fiche sont regardées. Une série reste
  dans cet état (épisode que TMDB n'a pas encore) n'est relue que si son nombre d'épisodes sans
  fiche change, ou après 12 h. Un TMDB muet ne décide rien et la série se relit au scan suivant.

## Conséquences

- La bibliothèque n'a plus besoin de MediaHub pour numéroter une série rangée dans un groupe. La
  fiche continue de lire MediaHub pour les statuts des saisons à demander.
- La fiche de demande et `episodeGroupId` envoyé à MediaHub suivent le même ordre : une demande
  faite depuis Onyx numérote les saisons comme les fichiers.
- Une série que MediaHub découpe autrement que les fichiers garde le découpage des fichiers dans
  Onyx. C'est voulu : les fichiers sont ce qu'on lit.
- Un épisode isolé qu'aucun ordre ne relie (fichier mal nommé) ne fait rien changer : il faut
  qu'un ordre en relie davantage que l'actuel.

## Alternatives écartées

- **Demander l'ordre à MediaHub à chaque fiche.** C'est ce qui ne marchait pas quand MediaHub ne
  le donnait pas, et une bibliothèque sans MediaHub n'aurait jamais eu de saison 2.
- **Exiger qu'un ordre relie tous les fichiers.** Un seul fichier mal nommé, ou un épisode que
  TMDB n'a pas encore, bloquerait toute la série.
- **Déduire à l'insertion de chaque épisode.** Le rangement se lit sur l'ensemble des fichiers :
  `S01E05` seul ne dit rien.
