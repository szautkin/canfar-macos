# Recherche : vos observations

Recherche est l’endroit où vivent, sur ce Mac, les observations que vous gardez : celles que vous avez
téléchargées, celles que vous avez enregistrées sans leur fichier, et vos découpes, chacune avec vos
notes, vos étiquettes et votre note de qualité. Cela fonctionne sans connexion. Ouvrez-la depuis sa
tuile de l’accueil, ou par **Aller ▸ Recherche** (⌘2).

![Recherche : la liste de vos observations, et l’une d’elles](../images/fr/03-research/research.png)

1. **Filtrer les téléchargements** : trouve une observation par sa cible, sa collection, son instrument
   ou son ID d’observation, et par les mots de vos notes et étiquettes.
2. Le bouton d’exportation à côté du compte : [Tout exporter](#tout-exporter).
3. **Ouvrir dans la Visionneuse FITS** : le fichier de l’observation, dans la visionneuse qui lui
   convient.
4. **Découper…** : une partie de l’observation, comme dans Rechercher.
5. **Supprimer le fichier…** : supprime le fichier et garde l’observation.
6. **Supprimer** : retire l’observation de Recherche.

## Faire entrer des observations dans Recherche

Depuis [Rechercher](02-search.md), dans le détail d’une observation ou le menu du clic droit d’un
résultat :

- **Télécharger** récupère le fichier dans votre dossier de téléchargement, et garde ici l’observation
  avec lui.
- Le bouton de téléchargement d’un fichier, dans l’onglet **Fichiers** du détail, garde ce fichier avec
  l’observation, à côté de son fichier principal.

Les téléchargements vont dans votre dossier de téléchargement, jamais par-dessus un autre fichier :
**Téléchargements**, sauf si vous en choisissez un autre dans **Réglages ▸ Général ▸ Téléchargements**,
ou avec **Modifier…** là où vous téléchargez. Recherche garde l’emplacement de chaque fichier.
- **Enregistrer dans Recherche** garde l’observation sans son fichier, pour des notes maintenant et un
  téléchargement plus tard.
- **Télécharger la découpe** garde ici la découpe, liée à son observation d’origine.

## La liste

La liste de gauche regroupe vos observations par collection, avec le nombre que chacune contient. Chaque
ligne montre l’aperçu, la cible, l’instrument et le filtre, et la taille du fichier. Des ciseaux
signalent une découpe ; une flèche, une observation gardée sans son fichier. Un portable et un nuage
disent où est son fichier : le portable allumé quand il est sur ce Mac, le nuage quand il est dans votre
stockage ([Ce Mac et votre stockage](#ce-mac-et-votre-stockage)). Le compte en haut dit combien il y en
a.

Clic droit sur une ligne : **Ouvrir le fichier**, **Afficher dans le Finder**, **Télécharger**,
**Envoyer une copie au stockage** ou **Récupérer une copie du stockage**, **Copier les détails** et
**Supprimer**.

Vos observations apparaissent aussi dans Spotlight, sur le Mac : cherchez-y une cible, une collection ou
un instrument, et choisir un résultat ouvre Verbinal.

## Une observation

Sélectionnez une ligne pour voir l’observation : son aperçu, sa cible, sa collection et son ID
d’observation, puis :

- **Métadonnées** : **Collection**, **ID de l'observation**, **Cible**, **Instrument**, **Filtrer**
  (le filtre), **AD**, **Déc**, **Date de début**, **Niv. étalonnage**.
- **Infos du fichier** : ses fichiers ensemble : le **Chemin** de son seul fichier, ou combien de
  **Fichiers** il a ; leur **Taille** ; quand il a été **Téléchargé** ; et s’ils sont **Présents**, en
  nommant celui qui manque. Pour une observation gardée sans aucun fichier, **Fichier** indique **Non
  téléchargé**. Une observation dont le seul fichier a été téléchargé à part, comme un `_x1d` de HST, est
  téléchargée : la liste montre son fichier, sa taille et où il est.
- **Fichiers** : les fichiers de l’observation : son fichier principal, puis ceux téléchargés un par un
  depuis l’onglet **Fichiers** ou par un assistant. Chacun montre où il est sur ce Mac et dans votre
  stockage, sa taille, et le portable et le nuage de son emplacement. Les boutons ci-dessous agissent
  sur ses fichiers.

Ses boutons :

| Bouton | Ce qu’il fait |
|---|---|
| **Ouvrir dans la Visionneuse FITS** | Ouvre son fichier principal — celui que **Télécharger** récupère, le choix de CADC pour l’observation — ou, sans lui, le premier fichier qu’elle a sur ce Mac, dans la visionneuse qui lui convient : la [Visionneuse FITS](04-fits-viewer.md) pour une image ou une table, **Ouvrir dans la visionneuse de cubes** pour un cube, **Ouvrir dans la Visionneuse Spec** pour un spectre, comme un `_x1d` de HST. Pour un fichier qui n’est pas FITS, **Ouvrir le fichier** l’ouvre dans son app habituelle. |
| **Ouvrir dans** | Chacun de ses fichiers sur ce Mac, dans les visionneuses qui peuvent le lire : tout fichier FITS dans la Visionneuse FITS ; un cube dans la [visionneuse de cubes](05-cube-viewer.md) ; un spectre dans la [Visionneuse Spec](17-spec-viewer.md). Le `_x1d` d’un spectre de HST s’ouvre ici dans la Visionneuse Spec, à côté du `_flt` qu’ouvre son **Ouvrir**. |
| **Afficher dans le Finder** | Montre ses fichiers sur ce Mac dans le Finder, sélectionnés ensemble. |
| **Voir sur le CADC** | La page de l’observation sur le site du CADC. |
| **Découper…** | L’[éditeur de découpe](02-search.md#découpes). |
| **Copier les détails** | Copie l’ID, la position, l’instrument et la date de l’observation en texte. |
| **Télécharger** | Pour une observation gardée sans son fichier : le récupère dans cette même fiche, avec ses notes. |
| **Récupérer du stockage** | Pour une observation dont le fichier n’est que dans votre stockage : le recopie sur ce Mac. Il reste aussi dans votre stockage. |
| **Télécharger de nouveau** | Quand le fichier est absent, ne peut pas être ouvert, ou est vide : le récupère à nouveau. |
| **Déplacer vers…** | Copie ou déplace ses fichiers entre ce Mac et votre stockage (ci-dessous). |
| **Supprimer le fichier…** | Supprime le fichier de ce Mac ; l’observation, ses détails et ses notes restent, et **Télécharger** le récupère de nouveau. Quand le fichier est aussi dans votre stockage, cette copie reste. Avec plusieurs fichiers sur ce Mac, il devient **Supprimer des fichiers…** et demande lesquels : chacun dit si une copie reste dans votre stockage, et un fichier dont la seule copie est ici commence décoché. |
| **Supprimer** | Retire l’observation de Recherche, et ses fichiers de votre disque. C’est irréversible. Vos notes sont gardées : si vous gardez de nouveau l’observation, elles reviennent. |

### Découpes

![Une découpe dans Recherche, avec son observation d’origine](../images/fr/03-research/research-cutout.png)

La fiche d’une découpe dit ce qu’elle est (**Découpe de** …) et la région qu’elle couvre.
**Observation d'origine** montre l’observation complète dont elle a été découpée, quand celle-ci est
aussi dans Recherche.

## Ce Mac et votre stockage

Le fichier d’une observation peut être sur ce Mac, dans votre stockage CANFAR, ou les deux. Son
emplacement s’affiche à côté de lui, dans la liste et dans **Fichiers** : un portable pour ce Mac et un
nuage pour votre stockage, chacun allumé là où est le fichier. Laissez le pointeur dessus pour le lire :
**Sur ce Mac seulement**, **Dans votre stockage seulement**, **Sur ce Mac et dans votre stockage**.

Ils disent seulement où il est. Pour copier ou déplacer les fichiers de l’observation, cliquez sur
**Déplacer vers…** — pour cette observation seulement : une découpe est sa propre fiche, pas
l’observation dont elle vient. Il faut être connecté à CANFAR.

- **Ce Mac** et **Votre stockage** sont côte à côte, avec l’endroit où vont les fichiers dans chacun, et
  le sens entre eux : **Vers votre stockage** ou **Vers ce Mac**. Il part vers là où les fichiers ne sont
  pas.
- **Fichiers** : chacun de ses fichiers, **Maintenant** et **Après**, l’endroit qui change allumé. Ceux
  qui peuvent partir sont cochés ; un fichier déjà là, ou qui n’est plus sur ce Mac, le dit.
- **Copier** (choisi d’abord) garde aussi les fichiers où ils sont ; **Déplacer** retire cette copie une
  fois la nouvelle en place, et le dit en orange.
- Quand chaque fichier est aux deux endroits, le choix est la copie à garder : **Garder sur ce Mac** ou
  **Garder dans votre stockage** ; le bouton est rouge, et demande encore une fois.
- Dessous, ce qui part, l’espace libre de votre stockage, et ce qui est retiré. Le bouton dit ce qui se
  passe : **Copier vers le stockage**, **Déplacer 2 fichiers vers ce Mac**, **Retirer du stockage** …

Chaque fichier part comme une tâche de la barre d’activité, sa ligne passant à une coche ; la feuille se
ferme une fois tous partis. Votre stockage les reçoit dans `Verbinal-Results/research/`. Ce que le
stockage refuse — un autre fichier de ce nom déjà là, une copie du stockage disparue — reste sous ce
fichier, et rien d’autre ne part. Retirer la copie sur ce Mac vérifie d’abord que celle de votre stockage
y est toujours. Le menu du clic droit de la liste garde **Envoyer une copie au stockage** et **Récupérer
une copie du stockage** pour un fichier.

Un déplacement copie toujours d’abord, et ne supprime l’autre copie qu’une fois la nouvelle en place :
un échec en cours de route laisse le fichier où il était. Verbinal ne retire jamais la dernière copie
d’un fichier : un fichier qui n’est que sur ce Mac s’en retire avec **Supprimer le fichier…**, qui
demande d’abord. Un fichier du même nom déjà dans votre stockage n’est jamais écrasé. Déplacements,
retraits et suppressions vous demandent chacun d’abord.

Retirer de ce Mac le fichier d’une observation libère de la place et garde ses détails, ses notes et
son emplacement dans votre stockage ; pour l’ouvrir de nouveau, il faut d’abord **Récupérer du
stockage**.

## Notes, étiquettes et qualité

![Les notes d’une observation](../images/fr/03-research/research-notes.png)

Sous les détails, chaque observation a vos notes :

1. **Qualité** : une à cinq étoiles, d’**Inutilisable** à **Excellente** ; **Effacer** retire la note.
2. **Étiquettes** : des mots séparés par des virgules, comme `utilisable, étalonnage, retraitement`.
3. **Notes** : ce dont vous voulez vous souvenir : conditions d’observation, notes de calibration, étapes
   de réduction. Elles indiquent leur dernière modification et leur nombre de mots, et **Copier** les
   copie.

Les notes s’enregistrent pendant la saisie. Le filtre du haut les cherche aussi.

## Recherche sur chaque appareil

Activez **Recherche** sous **Votre travail dans VOSpace** dans **Réglages ▸ Stockage**, et les détails de vos
observations, leurs notes, étiquettes et qualité sont gardés aussi dans votre stockage CANFAR : la même
Recherche sur chaque Mac où vous vous connectez, et dans Verbinal pour Windows et Linux à mesure qu’ils
suivent. Les fichiers non : chaque appareil télécharge les siens. Une note écrite ici atteint les autres
quelques secondes après la fin de votre saisie ; les leurs vous parviennent quand vous vous connectez, et
quand vous revenez dans Verbinal. Retirer une observation ici la retire là-bas aussi ; ses notes restent.
Une note modifiée sur deux Mac avant leur synchronisation garde les deux modifications quand elles
portent sur des parties différentes — son texte sur l’un, ses étiquettes sur l’autre. Quand les deux ont
modifié la même partie, celle de votre stockage reste et la vôtre attend votre choix dans **Réglages ▸
Stockage ▸ Conflits** ; une observation retirée sur un Mac mais modifiée sur un autre est gardée, avec sa
modification, et la question vous y est posée aussi.
Voir [Réglages ▸ Stockage](14-settings.md#stockage).

### Où Recherche garde ses fiches sur ce Mac

Le menu à côté du compte, en haut de la liste, dit où Recherche garde ses fiches sur ce Mac : dans un
fichier, comme toujours, ou dans la base de données de Verbinal. Vous seul les déplacez, avec
**Déplacer dans la base de données…** ou **Remettre dans un fichier…** ; aucune mise à jour et aucun
assistant ne le fait.

Le déplacement dans la base de données copie d’abord le fichier de Recherche dans une sauvegarde datée,
à côté de lui, puis écrit chaque fiche et la vérifie. Si une fiche ne revient pas telle qu’elle est
partie, rien n’est déplacé et Recherche reste dans son fichier. Vos fichiers et vos notes ne sont pas
touchés. **Remettre dans un fichier…** écrit de nouveau les fiches dans le fichier, les relit et les
vérifie avant de basculer.

## Tout exporter

![Exporter les données](../images/fr/03-research/export.png)

**Fichier ▸ Tout exporter…** (⇧⌘E) ouvre **Exporter les données** : un paquet de tout ce qui est à
vous, à archiver, à partager, ou à donner à un assistant IA. Le bouton d’exportation de Recherche l’ouvre
pour Recherche et les recherches.

1. Sous **Modules**, cochez ce qu’il faut inclure ; depuis le menu Fichier, tout est coché, chacun avec son
   compte :
   - **Recherche** : vos observations et vos notes ;
   - **Projets d’Analyse à distance** : chaque projet de ce Mac en entier, avec ses exécutions et leurs
     produits ; chacun de votre stockage CANFAR, son `project.json` tel que ce Mac l’a lu en dernier (ses
     exécutions restent dans votre stockage) ;
   - **Marques sur les images**, **Signets du ciel**, **Flux de travail** (les vôtres ; les modèles
     viennent avec Verbinal) ;
   - **Recherches enregistrées et récentes** ;
   - **Guides pour les assistants** : vos guides, les descriptions d’outils que vous avez écrites, vos
     consignes de session ;
   - **Historique du calcul à distance**, **Historique des tâches en lot**, **Les images que vous avez
     ajoutées**, **Lancements récents** et **Valeurs de lancement par défaut du Portail** (celles de votre
     compte : déconnecté, il n’y en a aucune à écrire).

   Chacun est la liste que Réglages ▸ Stockage peut garder dans votre stockage, telle qu’il l’y garde. Vos
   résultats — téléchargements, découpes, exports de recherche et figures — sont déjà des fichiers, dans
   Téléchargements et dans votre stockage.
2. Sous **Options**, **Inclure les fichiers téléchargés** copie aussi les fichiers FITS et les calepins
   dans le paquet ; il devient bien plus gros.
3. Cliquez sur **Exporter…**, choisissez un dossier, et cliquez sur **Exporter ici**. Verbinal y crée un
   dossier nommé d’après la date et l’heure.

Le paquet commence par un `README.md` et un `manifest.json` qui décrivent son contenu. Une fois fini,
**Exportation terminée** propose **Afficher dans le Finder**, **Copier le chemin**, **Partager…** et,
si vous êtes connecté, **Téléverser dans VOSpace**, qui place une copie compressée dans le dossier
`Verbinal-Exports` de votre stockage. Une notification signale la fin d’une exportation.

## Ce qu’un assistant peut faire ici

Il peut lister et lire vos observations et vos notes, en les trouvant comme le filtre (un mot d’une note,
ou une étiquette), écrire des notes, des étiquettes et des notes de
qualité (jusqu’à 50 à la fois), ouvrir des fichiers dans les visionneuses, télécharger ce que vous avez
gardé sans fichier ou un fichier d’une observation, découper et exporter. Il peut voir où est chaque
fichier, en envoyer une copie à votre stockage et la récupérer, et lire **Déplacer vers…**, l’ouvrir sur
une observation avec son choix pour que vous appuyiez, ou proposer les mêmes déplacements. Supprimer un fichier, de ce Mac ou de
votre stockage, ou une observation vous attend, sauf si vous avez autorisé ce type de modification. Il
ne retire jamais la dernière copie d’un fichier, et il ne peut pas déplacer les fiches de Recherche
entre leur fichier et la base de données : cela vous revient.
