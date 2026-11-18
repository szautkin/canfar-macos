# Visionneuse Spec

La Visionneuse Spec est l’endroit où l’on ouvre, regarde et mesure des spectres : un spectre extrait
de HST ou de JWST, un produit ESPaDOnS, une image à une dimension, ou une table que vous avez écrite
vous-même. Elle fonctionne sans connexion. Ouvrez-la depuis sa tuile de l’accueil, ou par
**Aller ▸ Visionneuse Spec** (⌘9).

Ce que l’on mesure sur les spectres — le profil d’une raie, le continu, des époques empilées, des vitesses
radiales, un décalage vers le rouge — s’exécute sur CANFAR, dans votre propre session de calcul : voir
[Analyses](#analyses).

## Ouvrir un spectre

- **Dans un projet** (voir [Les projets](#les-projets)) : **Ajouter une source** sous sa liste —
  **Depuis ce Mac…**, **Depuis Recherche** ou **Depuis le stockage** — ou déposez un fichier sur la
  visionneuse.
- **Sans projet**, pour regarder un fichier : **Ouvrir…** sur l’écran de départ, ou déposez-y un
  fichier. Les analyses demandent un projet.
- Depuis la [Visionneuse FITS](04-fits-viewer.md) : une table qui contient un spectre a
  **Ouvrir dans la Visionneuse Spec**.
- Depuis [Recherche](03-research.md) : **Ouvrir dans** sur n’importe quel fichier d’une observation, comme
  son `_x1d`.
- Depuis [Rechercher](02-search.md) : **Ouvrir dans la Visionneuse Spec** dans le détail
  d’un spectre. Elle trouve quel fichier est le spectre d’après les en-têtes des fichiers, et le garde
  dans Recherche.
- Depuis le [Stockage](09-storage.md) : **Ouvrir** sur un spectre FITS, ou **Ouvrir dans la Visionneuse
  Spec** sur une table.
- Depuis la [Visionneuse Cube](05-cube-viewer.md) : **Envoyer à la Visionneuse Spec**, dans la sonde de
  spectre, envoie le spectre du pixel sondé, sur l’axe spectral du cube. Un axe de vitesse est affiché
  en fréquences, d’après la fréquence de repos du cube, et la Visionneuse Spec le dit. **Envoyer son
  spectre à la Visionneuse Spec**, sur un cercle ou une boîte, envoie le spectre moyen des spaxels qu’il
  contient.
- Elle lit :
  - les tables FITS, comme un `_x1d` de HST, un `x1d` de JWST ou un spectre SDSS ;
  - les images dont les rangées sont un spectre, comme les produits ESPaDOnS du CFHT ;
  - les images séparées de flux, de longueurs d’onde et de blaze, une rangée par ordre, comme les
    fichiers `e` de SPIRou au CFHT ;
  - les images à une dimension avec un axe de longueur d’onde ;
  - les cubes d’un seul pointage le long d’un axe spectral, comme les spectres réduits ACSIS du JCMT :
    l’axe tel que le fichier l’écrit (une fréquence reste une fréquence), σ de la variance à côté, et
    l’intensité en K sur l’échelle de température que nomme le fichier (TA*, la température d’antenne
    corrigée, pour le JCMT) — jamais changée en flux, ce qui demanderait les rendements du télescope ;
  - les tables CSV et ECSV.

Un fichier qui ne contient aucun spectre le dit, et rien d’autre ne change.

Avec un projet ouvert, un fichier ouvert depuis un autre écran n’y entre que si vous le dites : la
Visionneuse Spec demande **Ajouter b.fits à « 16293-2422 » ?** — **Ajouter** ou **Annuler**.

## Les sources

Chaque fichier ouvert est une source dans la liste de gauche ; celle qui est sélectionnée est
affichée. Dans un projet, le menu d’une source a **Retirer du projet** : le fichier sort du projet et
n’est jamais supprimé, et **Édition ▸ Annuler** le remet tel qu’il était. Sans projet, **Fermer** la
ferme. **Afficher dans le Finder** montre son fichier.

**Supprimer…**, en dessous dans un projet, est le fichier lui-même, et demande d’abord. Il nomme les
autres projets qui renvoient au fichier — ils le gardent, affiché comme introuvable — et qui le
supprime : un fichier que seul ce Mac a va à la Corbeille (et hors du projet) avec **Placer dans la
Corbeille** ; un fichier que Recherche garde y est supprimé, selon les règles de Recherche
(**Afficher dans Recherche**) ; un fichier de votre stockage est supprimé dans Stockage, qui demande
d’abord (**Afficher dans Stockage**).

Certains fichiers contiennent plus d’un spectre. Un produit ESPaDOnS en contient quatre : normalisé
ou non, chacun avec ou sans la correction automatique des longueurs d’onde. Un fichier `e` de SPIRou en
contient deux par fibre — divisé par son blaze, la vue plate sur laquelle il s’ouvre, et tel qu’extrait —,
la fibre scientifique, AB, en premier. Ses longueurs d’onde sont dans le vide, comme mesuré sur les raies
K I et Al I de Gl 251 (elles s’accordent dans le vide, et seraient décalées de 82 km/s dans l’air), et il est
tel qu’observé : sa BERV n’est pas appliquée, et **Source** le dit.
**Spectre** choisit celui qui est affiché.

## Les projets

> **Analyse à distance.** Les projets et les analyses sont dans **Analyse à distance**, une tuile à
> part sur l’écran d’accueil, verrouillée tant que vous n’êtes pas connecté. Spec Viewer sert à
> regarder : un fichier que vous y regardez va dans un projet avec **Ajouter au projet**, dans son
> volet Source ou le menu de sa ligne. Analyse à distance montre les sources d’un projet comme Spec
> Viewer montre les siennes ; ce qui suit décrit son écran.

Un projet garde des spectres étudiés ensemble — et aussi des images et des tables de photométrie —,
et la façon dont ils sont affichés : leurs unités, les listes de raies et z, et celui qui est
sélectionné. Il s’enregistre à mesure que vous les changez. Il renvoie à chaque fichier là où il est :
rien n’y est déplacé ni copié, et retirer un fichier du projet ne le supprime jamais. Les marques n’y
sont pas copiées non plus : elles restent avec chaque fichier, qui montre ainsi ses marques dans tout
projet, et hors de tout projet.

- **Où il est gardé.** D’abord dans votre stockage CANFAR, dans `Verbinal-Analysis/<dossier>/project.json` :
  il s’ouvre sur tout Mac où vous vous connectez, et hors ligne sur celui-ci, depuis la copie de ce Mac.
  Sur ce Mac quand vous le choisissez, et quand vous êtes déconnecté ou que votre compte n’a pas de
  stockage CANFAR. La Visionneuse Spec le dit une fois ; ensuite, un badge d’ordinateur portable à côté
  du titre du projet le dit. Un badge de nuage signifie le stockage.
- **Sans projet**, l’écran de départ offre **Nouveau projet…**, **Ouvrir un projet**, et **Ouvrir…**,
  un fichier sans projet.
- **Nouveau projet…** : son titre et où il est gardé. Il commence vide. Avec des fichiers ouverts, on
  vous demande **Ajouter ce qui est ouvert à « … » ?** — **Ajouter**, ou **Commencer vide**, qui les
  ferme ; leurs fichiers restent où ils sont.
  - **Un titre est celui d’un seul projet.** Un titre comme celui d’un autre projet, quelle que soit sa
    casse, est refusé, et le même titre avec la date du jour est proposé. Son dossier est le titre tel
    que le stockage CANFAR prend un nom (« NGC 6720 North » dans `NGC_6720_North`), avec l’heure ajoutée
    quand ce dossier est pris.
- **Un projet ouvert montre la visionneuse**, même vide : sa liste à gauche, avec **Ajouter une
  source** en dessous.
- **Projet**, le troisième onglet du panneau latéral : le titre et les notes, que vous pouvez changer ;
  où il est gardé ; combien de sources et d’exécutions il a. Un nouveau titre garde le dossier du projet
  tel qu’il a été créé.
- **Un fichier que ce Mac n’a pas** reste dans le projet, listé sous **Absent de ce Mac**.
  **Localiser…** le trouve là où il est maintenant, et il s’affiche tel qu’il était gardé ; ouvert
  depuis Recherche ou votre stockage, il s’affiche aussi. **Retirer du projet**, dans son menu, l’en
  sort.
- **Un assistant** n’ajoute un fichier au projet ouvert que si son appel le dit, et n’en retire un que
  comme Retirer du projet le fait : le fichier reste. La barre dit lequel — **Un assistant a ajouté
  b.fits.**, avec **Retirer du projet**, ou **Un assistant a retiré b.fits du projet.**, avec **Le
  remettre** — et un titre ou des notes qu’il change sont des propositions du genre des notes : elles
  s’appliquent aussitôt ou attendent dans En attente, selon votre réglage pour les notes (Réglages ▸
  Agent IA).
- **Le menu du projet**, au-dessus des sources :
  - **Nouveau projet…**, comme ci-dessus.
  - **Ouvrir un projet** : tous les projets par leur titre, un nuage pour le stockage et un portable
    pour ce Mac. Il ouvre chaque fichier depuis l’endroit où il se trouve : votre stockage, Recherche,
    ou ce Mac.
  - **Copier dans le stockage CANFAR…** : un projet créé sur ce Mac, une fois connecté. Il s’ouvre
    ensuite depuis le stockage, et la copie sur ce Mac reste jusqu’à ce que vous la supprimiez.
  - **Supprimer la copie sur ce Mac…** : seulement pour un projet qui est aussi dans votre stockage. Il
    y reste.
  - **Fermer le projet** : le projet et ses spectres.
  - **Supprimer le projet…** (aussi au bas de l’onglet Projet) : son fichier et ses exécutions, avec
    leurs résultats, sont supprimés de l’endroit où il est gardé — votre stockage CANFAR et sa copie
    sur ce Mac, ou ce Mac. On vous dit d’abord ce qui part et ce qui reste : les fichiers auxquels il
    renvoie restent où ils sont, avec leurs marques. Pas hors ligne : votre stockage est d’abord
    interrogé.
- **Supprimé sur un autre Mac.** Un projet supprimé sur un autre Mac, ou dans Stockage, n’y est pas
  réenregistré depuis celui-ci : la barre le dit, et ce que ce Mac affiche reste ouvert jusqu’à ce que
  vous le fermiez.
- **Deux Mac.** Chaque enregistrement avance d’une révision. Quand un autre Mac a enregistré le projet
  depuis que celui-ci l’a lu, les deux sont fusionnés champ par champ : un spectre ajouté de part ou
  d’autre est gardé, et quand les deux ont changé la même chose, celle du stockage est gardée. Sans
  réseau, les changements restent sur ce Mac (la barre le dit) et partent avec l’enregistrement suivant.

## Ce qui a été lu

À côté de la liste, la Visionneuse Spec dit ce qu’elle a lu, et comment :

- **Lu comme** : le genre de fichier, et les colonnes ou rangées qu’elle a prises.
- **Points** et **Plage** : la taille du spectre, dans sa propre unité.
- **Flux** et **Incertitude** : l’unité du flux, comme le fichier l’écrit, et si le fichier donne
  une incertitude.
- **Longueurs d’onde** : dans l’air, dans le vide, ou non précisé.
- **Déjà corrigé** : une correction de vitesse que la chaîne de traitement du fichier a déjà
  appliquée, comme la correction héliocentrique d’un produit ESPaDOnS. Une vitesse radiale mesurée
  dessus ne doit pas être corrigée une seconde fois.
- **Supposé, car le fichier ne le dit pas** : chaque unité ou fait que le fichier omet, et ce que la
  Visionneuse Spec a pris à sa place. Un produit ESPaDOnS, par exemple, écrit ses longueurs d’onde en
  nm sans le dire.

## Le graphique

Le spectre sélectionné est tracé en pleine résolution à tout zoom : une raie étroite n’est jamais
moyennée au point de disparaître. Les ordres échelle alternent en bleu et en orange, de sorte que là
où ils se recouvrent, vous voyez les deux. Le curseur lit la longueur d’onde et le flux sous lui, et,
quand le fichier donne une incertitude, σ et le S/B.

Tout ce que fait le graphique a une commande au-dessus de lui. **?** liste chaque geste.

- **Déplacer · Sélectionner une bande · Marquer une raie** dit ce que fait un glissement sur le
  graphique : se déplacer le long du spectre, sélectionner une bande, ou, d’un clic, marquer une raie.
  Échap revient à **Déplacer**.
- Les loupes réduisent et agrandissent autour du milieu de la vue (⌘− et ⌘+) ; **Ajuster**, ⌥⌘0 ou un
  double-clic affiche tout le spectre.
- Faites défiler, ⌘-défilez ou pincez pour zoomer autour du pointeur ; balayez ou faites glisser pour
  vous déplacer le long du spectre.
- ⌥-défiler zoome le flux ; **Flux automatique** rend la plage à ce qui est affiché.
- ⌘-glisser sélectionne une bande, quel que soit l’outil ; **Effacer la bande**, ou Échap, l’efface.
- La bande sous le graphique est le spectre entier, avec ses marques et la bande sélectionnée, et
  l’intervalle que montre le graphique encadré. Faites glisser le cadre pour le déplacer, un de ses bords
  pour l’élargir ou le rétrécir, ou ailleurs pour en tracer un nouveau ; un clic le centre à cet endroit,
  et un double-clic affiche tout.

Au-dessus du graphique, le menu **Unité spectrale** affiche l’axe en Å, nm, µm, cm⁻¹, GHz, MHz ou keV,
et le menu **Unité de flux** affiche le flux dans toute unité vers laquelle il se convertit, comme le Jy
ou les magnitudes AB. Le choix d’une unité ne change que ce que vous voyez : les mesures se font sur les
données dans leurs propres unités. **±1σ** affiche ou masque la bande de l’incertitude du fichier.

**Lisser** dessine le spectre lissé, pour voir une raie faible à travers le bruit : **Hanning** (¼ ½ ¼,
les trois canaux du radioastronome), un **Boxcar** de 3, 5 ou 9 canaux, ou une **Gaussienne** de FWHM 2,
3, 5 ou 10 canaux. Chaque ordre d’un spectre échelle est lissé à part ; une lacune reste une lacune, et
au bord, les canaux qui s’y trouvent sont utilisés. La bande ±1σ, ainsi que le σ et le S/B du curseur,
sont ceux du spectre lissé. Le menu indique le lissage choisi, et la légende d’une figure le dit
(« Lissé par Hanning »). C’est pour l’œil seulement : les analyses, les données d’Exporter et le
`get_spectrum` des assistants prennent le spectre tel qu’il a été lu.

Quand le fichier nomme le repos d’une raie (le `RESTFRQ` d’un spectre radio, ou un `RESTWAV`), la
section **Vitesse** du menu affiche l’axe en km/s à partir de lui, comme un radioastronome lit une raie :

- dans la convention radio ou optique, celle qu’a utilisée l’observatoire (`DOPPLER`) en premier ;
- dans le référentiel de l’axe du fichier, et en LSRK quand ce référentiel est barycentrique ou
  héliocentrique et que le fichier donne la direction. Le LSRK est le mouvement du Soleil de 20 km/s
  vers 18 h +30° (B1900), comme le définit astropy. Le référentiel de la source vient en premier quand
  le fichier le nomme (`SSYSSRC`).

L’axe est nommé avec sa convention et son référentiel, par exemple « Vitesse, radio, LSRK (km/s) ». La
légende d’une figure donne le repos et la raie (`MOLECULE`, `TRANSITI`). Des longueurs d’onde dans l’air
ne reçoivent pas de vitesse : par rapport à un repos dans le vide, elles seraient décalées de 82 km/s.
Une bande choisie, ou un centre saisi, sur un axe de vitesse va à une exécution dans l’unité propre du
spectre, et une marque reste sur sa raie dans toute unité.

Un spectre dont le fichier ne nomme aucun repos, le plus souvent optique, reçoit un axe de vitesse à partir
d’une raie que vous marquez : le bouton jauge d’une marque de raie dans **Marques** affiche l’axe en km/s à
partir d’elle. Le repos est la position de la marque dans le milieu propre du spectre, donc aussi pour un
spectre dans l’air ; le menu offre alors ses conventions et référentiels, nommés « depuis Hα ».

Tant que l’axe affiche une vitesse, le **Résultat** d’un ajustement donne, sous ses valeurs dans l’unité des
données, ce que rapporte un radioastronome : le centre en vitesse, la largeur à mi-hauteur et les σ en
largeurs de vitesse, et le flux de la raie en intensité intégrée, par exemple en K km/s.

Une table écrite sur un axe de vitesse dit, dans ses métadonnées (dans un CSV, ses commentaires), le repos,
la convention, le référentiel et le décalage dont elle part, et se rouvre donc sur le même axe.

## Raies et décalage vers le rouge

**Raies** au-dessus du graphique superpose au spectre des raies connues, tirées de listes gardées dans
Verbinal avec leurs sources (la liste de raies du SDSS et la base de données spectrales atomiques du NIST) :

- **Nébuleuses et galaxies** : Hα, Hβ, [O III], [N II], [S II], [O II] et les autres raies d’émission des
  régions H II, des nébuleuses planétaires et des galaxies à formation d’étoiles.
- **Étoiles et galaxies, absorption** : Ca II H et K, Mg b, Na D, le triplet du Ca II et les raies de
  Balmer.
- **Ultraviolet : quasars et étoiles chaudes** : Lyα, C IV, C III], Mg II et leurs voisines, vues dans
  l’optique au décalage d’un quasar.
- **Hydrogène et hélium du proche infrarouge** : les raies de Paschen et de Brackett, et l’hélium à
  1,083 µm.
- **Radio : molécules et masers** : le CO et ses isotopologues, HCO⁺, HCN, HNC, CS, SiO, N₂H⁺ et d’autres
  traceurs de gaz dense, [C I] et [C II], H I à 21 cm, OH, l’eau et l’ammoniac, et le maser de méthanol, par leurs
  fréquences de repos (CDMS et Lovas 2004).

Les raies sont tracées au décalage vers le rouge du champ **z** à côté du menu : tapez-le, ou avancez-le
pas à pas. Chaque liste est écrite dans le vide. Un spectre dans l’air reçoit les longueurs d’onde dans
l’air (Morton 2000), et **Longueurs d’onde** dans le menu choisit l’air ou le vide quand le fichier ne le
dit pas. Approchez le pointeur d’une raie et la lecture dit à quelle distance elle est, en km/s. Cliquez
avec le bouton droit sur une raie, puis **Marquer Hα ici**, pour la garder comme marque à vous, nommée.
Les listes, leur z et leur milieu figurent dans la légende d’une figure exportée.

## Les marques

Les marques nomment ce que vous trouvez sur un spectre : une raie, ou une bande sur une partie de
celui-ci, comme la fenêtre d’une raie ou du continu. Elles sont gardées avec le fichier, en longueurs
d’onde, de sorte qu’elles restent sur leur détail dans toute unité où vous affichez le spectre.

- Avec **Sélectionner une bande** (ou ⌘-glisser), sélectionnez une bande, puis **Marquer la bande**.
- Avec **Marquer une raie**, cliquez sur le graphique là où est la raie. Ou cliquez avec le bouton droit
  sur le graphique, puis **Marquer une raie ici**.
- La liste **Marques** à côté du graphique donne chaque marque et sa position dans l’unité affichée,
  dans l’ordre le long du spectre comme le graphique les trace. Tapez le libellé d’une marque et appuyez
  sur Retour pour le garder ; cliquez sur une marque pour la mettre en évidence et centrer la vue dessus ;
  sa corbeille la supprime. Cliquez avec le bouton droit sur une marque du graphique pour la retirer.
- ⌘Z annule une marque ajoutée, renommée ou supprimée ; ⇧⌘Z la rétablit.
- **Filtrer les marques…** trouve les marques par les mots de leurs libellés ou par leur position :
  « Hα », « Ha » et « H alpha » trouvent tous Hα, « OIII » trouve [O III], et « 656 » trouve ce qui est à
  656 nm. Son menu n’affiche que les raies, les bandes ou les étiquettes, et seulement les vôtres ou
  celles de l’assistant. La liste compte ce qui est trouvé (« 2 sur 7 »), le graphique et la bande
  montrent le reste en pâle, et les mots trouvent aussi les marques des autres spectres ouverts, sous
  **Dans les autres sources** : un clic affiche ce spectre à sa marque.
- **‹ ›** passent à la marque précédente ou suivante le long du spectre, parmi celles trouvées.

Les libellés proches sont écrits l’un sous l’autre, de sorte qu’aucun n’en couvre un autre.

Vos marques sont vermillon, celles d’un assistant vert bleuté.

## Exporter

**Exporter…** au-dessus du graphique enregistre une figure du spectre ou ses données, en entier ou en
partie, comme le font les visionneuses FITS et de cubes :

- **Spectre entier**, la **Vue à l’écran**, la **Bande sélectionnée**, ou **Autour** de la marque mise en
  évidence (une bande avec sa largeur de nouveau de chaque côté ; une raie avec ±0,5 % de sa longueur
  d’onde, ±1 500 km/s).
- Une **Figure** est le graphique tel que vous le voyez — ses unités, sa bande ±1σ et ses marques — sur la
  planche qu’a la figure de chaque visionneuse : l’objet, l’instrument, le fichier et quand la figure a été
  faite en haut ; en dessous, une légende de ce qu’elle montre du spectre (la région et son intervalle),
  l’unité de flux, le nombre de points, la date d’observation, le pouvoir de résolution, l’air ou le vide,
  et les marques ; et, pour un spectre échelle, combien d’ordres elle montre, qui alternent de couleur ;
  son lissage, quand il est lissé ;
  d’où vient le spectre (l’observation de CADC, votre stockage ou ce Mac, et son
  programme) ; et « Exporté depuis Verbinal ». Un ECSV dit aussi d’où il vient dans son en-tête. Choisissez son thème, sa police, la couleur et l’échelle du texte ; la
  Visionneuse Spec garde vos choix. Avec un fond transparent, l’aperçu montre un damier là où la page
  transparaîtra : l’encre foncée de Journal clair est pour une page claire, l’encre claire de Cockpit
  sombre pour une page sombre. Enregistrez-la en PNG 2× ou 4×, ou en PDF.
- Les **Données** sont un tableau des points : ECSV, qu’astropy lit avec ses unités et ce que l’on sait du
  spectre, ou CSV, avec l’unité de chaque colonne dans son nom. Écrivez-le dans les unités affichées ou
  dans celles du fichier. La Visionneuse Spec ouvre ce qu’elle écrit.

Quand vous gardez vos résultats dans le stockage CANFAR, les exports y vont aussi (Réglages ▸ Stockage).

## Analyses

> **Analyse à distance.** Les projets et les analyses sont dans **Analyse à distance**, une tuile à
> part sur l’écran d’accueil, verrouillée tant que vous n’êtes pas connecté. Spec Viewer sert à
> regarder : un fichier que vous y regardez va dans un projet avec **Ajouter au projet**, dans son
> volet Source ou le menu de sa ligne. Analyse à distance montre les sources d’un projet comme Spec
> Viewer montre les siennes ; ce qui suit décrit son écran.

Une analyse mesure quelque chose sur les spectres ouverts, et dit à quel point s’y fier. Chacune
s’exécute sur CANFAR : le code d’analyse de Verbinal, sur l’image de calcul que vous choisissez, dans
votre session de calcul et sur votre allocation. Rien ne s’en exécute sur ce Mac, et chaque exécution est
gardée, avec tout ce avec quoi elle a tourné, pour être relue, modifiée et relancée. **Source · Analyses**,
au-dessus du panneau latéral, les affiche.

### Se préparer

La pastille en haut d’**Analyses** dit si les analyses CANFAR peuvent s’exécuter. **Préparer…** choisit
l’image de calcul (elle est aussi dans **Réglages ▸ Calcul IA**) et la vérifie : Verbinal met son code
d’analyse dans votre stockage, dans `.verbinal/analysis/<version>/` ; vérifie le Python de l’image et les
paquets dont chaque analyse a besoin ; et calcule une réponse connue pour chaque paquet et chaque
analyse. Une réponse fausse ne bloque que ce qu’elle concerne : celle d’un paquet, les analyses qui en ont
besoin ; celle d’une analyse, cette analyse. La pastille dit lesquelles, et **Préparer…** quoi faire.

La pastille nomme aussi l’image sur laquelle les analyses s’exécutent : celle de la session en cours, ou
sinon celle choisie. Sur une session où l’exécuteur de Verbinal ne répond pas, elle dit **pas
d’exécuteur**. Les analyses y sont alors bloquées jusqu’à ce que vous choisissiez une image qui l’a et
arrêtiez la session (voir [Calcul à distance](10-remote-compute.md)).

### En préparer une

**Analyses** a trois parties : **Analyse**, **Résultat** et **Exécutions**.

- **Analyse** liste les analyses. Choisissez-en une et la liste se replie sur elle, avec son formulaire :
  les spectres sur lesquels l’exécuter (cochez-les quand elle en prend plusieurs), la **Bande** — **Le
  spectre entier** ou la bande sélectionnée sur le graphique — et ses valeurs, chacune avec ce qu’elle
  fait et sa valeur par défaut. Les valeurs sur l’axe, et ses intervalles comme **Laisser de côté** de
  **Ligne de base**, se saisissent dans l’unité qu’affiche le graphique, km/s compris — un intervalle comme
  vous l’écririez, `6555–6570, 6580–6590`, avec un trait d’union ou `to` aussi. Changez d’unité, et ce que
  vous avez saisi la suit. Sur un axe de vitesse, une exécution est préparée dans l’unité propre du spectre
  (le GHz pour un spectre radio), car elle ne garde pas de repos, et son relevé dit l’unité. Certaines
  valeurs sont remplies pour vous, ce que dit le texte sous le champ, jusqu’à ce que vous saisissiez les
  vôtres : les **Centres de départ** d’une raie d’après les pics les plus forts de la bande ; **Laisser de
  côté** d’après les marques de bande du spectre, celles dans la bande quand l’exécution porte sur elle ; et
  le **rms par canal** et les **Canaux de la ligne de base** de **Moments de raie** d’après l’exécution de
  **Ligne de base** du spectre — « D’après Ligne de base, exécution … ». Le rms n’est rempli que pour un
  spectre sans erreurs, et les canaux que sur le **Spectre soustrait** de Ligne de base, celui dont sa ligne
  de base a été retirée.
- **Avant d’exécuter**, ce que Verbinal peut voir des spectres et du formulaire est dit au-dessus
  d’**Exécuter** : un spectre sans colonne d’erreur, un qui ne dit pas air ou vide, des spectres dans l’air
  et dans le vide, dans des référentiels différents ou les uns corrigés et pas les autres, une bande
  restée sélectionnée que l’analyse n’utiliserait pas. Chacun dit ce qu’il change au résultat, et a ses
  boutons : l’un change le formulaire, l’un le change et relance, l’un dit ce que le fichier ne dit pas
  (plus bas). Un assistant reçoit la même liste, avec les mêmes boutons.
- **Une exécution qui ne peut rien trouver attend**, et la raison est sous **Exécuter**. Un cas est une
  bande qui ne contient aucun point d’un spectre ; la raison dit où sont ses points. L’autre est un
  **Décalage vers le rouge par gabarit** d’un spectre que les gabarits ne peuvent atteindre à aucun décalage essayé,
  comme une raie radio. Les gabarits vont de l’ultraviolet au proche infrarouge, étirés jusqu’au
  **Décalage maximal**. Un assistant reçoit la même chose, avant que rien ne soit envoyé.
- **Une exécution a besoin d’un projet.** Chaque exécution est gardée dans le projet ouvert : **Exécuter**
  attend donc qu’il y en ait un — choisissez **Nouveau projet…** ou **Ouvrir un projet** dans le menu du
  projet. Une exécution ne crée jamais de projet d’elle-même. Un assistant reçoit la même chose, avec les
  projets qui contiennent déjà le spectre.
- **Exécuter** reste en vue au bas du panneau. Pendant une exécution, il dit chaque étape et depuis
  combien de temps : mettre le code d’analyse de Verbinal dans votre stockage, vérifier l’image de calcul,
  envoyer les spectres, démarrer votre session de calcul quand elle n’est pas lancée, exécuter, et lire le
  résultat. Une exécution qui échoue dit pourquoi et quoi faire ; **Détails** donne le reste.

### Lire un résultat

- **Résultat** dit d’abord ce qui peut ne pas aller — chaque avertissement avec ses boutons, comme
  « Élargir à 400 km/s et relancer » — puis chaque valeur avec son σ et son unité, écrite avec les
  chiffres que son σ permet, puis ce sur quoi elle a tourné : les spectres, la bande, chaque valeur et ce
  que vous avez dit des spectres.
- Tant qu’**Analyses** est affiché, dans n’importe laquelle de ses parties, le graphique montre le résultat sur
  le spectre : le modèle ajusté, le continu, l’empilement, et la bande. Sa légende y est tant qu’une part du
  résultat est en vue. Avec **Source** choisi, le graphique est celui de la source seule.
- **Modifier et relancer** remet les spectres, la bande et les valeurs de l’exécution dans le
  formulaire, pour les modifier et relancer.
- **Afficher le code** montre le code qui a tourné, et un script Python qui redonne les nombres de cette
  exécution à partir de son propre spectre, de ses valeurs et de sa graine. **Ouvrir dans Calcul à
  distance** met ce script dans l’éditeur du [Calcul à distance](10-remote-compute.md), pour le modifier
  et l’exécuter vous-même.
- **Copier les valeurs** et **Exporter…** emportent les valeurs, les séries et la figure.
- Un produit qui contient des spectres — l’empilement d’Empiler des époques, le spectre normalisé de
  Normaliser le continuum — a **Ouvrir dans la Visionneuse Spec** : il s’ouvre comme une source, le
  spectre que l’exécution a produit montré d’abord, puis les autres qu’il contient (chaque époque ; le
  spectre tel que lu et son continuum), à mesurer comme toute source. Quand un projet est ouvert, on
  vous le demande d’abord, comme pour tout fichier ; le projet renvoie au produit là où l’exécution l’a
  gardé. Son volet **Source** indique **Produit par** : l’analyse, l’exécution et ses sources.

### Exécutions

Chaque exécution est gardée dans le projet, dans `runs/<id>/` : sa demande, les spectres sur lesquels
elle a tourné, son résultat et `run.json`, son relevé. **Exécutions** les liste, une qui a échoué aussi,
chacune avec ce qu’elle a trouvé, comme le centre d’une raie. Choisissez-en une pour la lire dans
**Résultat** ; **Supprimer l’exécution…** la supprime avec ses produits ; **Exporter toutes les
exécutions…** écrit toutes les exécutions terminées d’une analyse en un tableau, une ligne chacune. **Exécuter**
exécute toujours : une exécution antérieure des mêmes spectres et valeurs reste dans **Exécutions**, à
côté de la nouvelle.

### Ce que le fichier ne dit pas

Le panneau **Source** dit, pour chaque spectre, ce qu’une analyse prend de son fichier, et vous pouvez
dire ce que le fichier ne dit pas, ou dit à tort : **Longueurs d’onde** (air ou vide), **Unité de l’axe**
(quand Verbinal l’a supposée), **Référentiel** (tel qu’observé, héliocentrique ou barycentrique) et, pour
la photométrie, **Magnitudes** (AB). Chacun dit d’où il vient : du fichier, supposé (une hypothèse de
Verbinal), **Vous l’avez dit**, ou **Vous l’avez dit ; le fichier dit autre chose**. Ce que vous dites est
gardé avec le spectre dans le projet et ne change jamais le fichier ; une exécution dit qu’elle l’a
utilisé, et une exécution avec un autre fait est une nouvelle exécution.

Une table de photométrie dont les magnitudes ne disent pas leur système n’est pas ouverte : son message
a **Ces magnitudes sont AB**, qui l’ouvre avec cela dit par vous. Les magnitudes Vega ne sont pas prises,
car le point zéro de chaque bande devrait être deviné.

### Les analyses

<!-- analyses: generated from AnalysisCatalog; edit the descriptors, not this table -->
| Analyse | Où elle s'exécute | Ce qu'elle fait | Méthode | Outil |
|---|---|---|---|---|
| **Ajuster le profil de raie** | Sur CANFAR | Ajuste à une raie, dans une bande, une à trois composantes gaussiennes ou de Voigt et leur continuum, chaque valeur avec son σ. | Composantes Gaussian1D ou Voigt1D d'astropy.modeling sur un continuum constant ou linéaire, ajustées par moindres carrés à région de confiance sur des données mises à l'échelle ; chaque σ vient de nouveaux ajustements sur des tirages Monte-Carlo des erreurs par canal, élargi de √χ²ᵣ quand χ²ᵣ dépasse 1 de plus de trois fois sa dispersion, sauf demande contraire | `spec_fit_line_profile` |
| **Moments de raie** | Sur CANFAR | Mesure l'intensité intégrée, le centroïde et la dispersion d'une raie d'émission sur une fenêtre, sur une ligne de base nulle, sans présumer de sa forme. | Sur les canaux de la bande, chacun large de la moitié de la distance entre ses voisins, d'une raie sur une ligne de base nulle : le moment 0 la somme du flux fois la largeur, le moment 1 le centroïde pondéré par le flux et le moment 2 la dispersion pondérée par le flux, ces deux-là éventuellement sur les canaux au-dessus d'un seuil en σ ; chaque σ propagé au premier ordre depuis les erreurs des canaux ou le rms donné, le bruit des canaux pris comme indépendant — sans l'incertitude de la ligne de base sauf si ses canaux sont donnés, jamais celle de l'étalonnage | `spec_line_moments` |
| **Normaliser le continuum** | Sur CANFAR | Ajuste le continuum sous un spectre, en laissant ses raies de côté, et divise le spectre par lui. | spline cubique aux moindres carrés sur nœuds fixes de scipy (LSQUnivariateSpline) ou médiane glissante passant par les points du continuum, trouvés par rapport à une médiane glissante puis par écrêtage σ asymétrique itératif ; σ le plus grand de l’erreur de chaque point et de la dispersion des points du continuum ; le S/B tiré de la mesure robuste de cette dispersion, 1,4826 × l’écart absolu médian, élargie pour les queues que l’écrêtage a coupées | `spec_normalize_continuum` |
| **Ligne de base** | Sur CANFAR | Ajuste un polynôme aux canaux sans raie d’un spectre et le retranche, en donnant le rms de ce qui reste. | numpy.polynomial.Polynomial.fit de l’ordre choisi, par moindres carrés, sur les canaux hors des fenêtres de raie — ou, sans fenêtres, sur ceux que garde un écrêtage itératif : un canal dont le résidu, rapporté à son σ quand le fichier a des erreurs, s’écarte de leur médiane de plus de 3 × leur rms robuste (1,4826 × l’écart absolu médian) est laissé de côté avec un canal de chaque côté — chacun pondéré par 1/σ quand le fichier a des erreurs ; le spectre soustrait garde le σ de chaque canal, sinon le rms | `spec_baseline` |
| **Empiler des époques** | Sur CANFAR | Place plusieurs spectres d’une même source sur une même grille et les combine. | Spectres mis dans les unités du premier (astropy), l’air ramené au vide quand les deux sont présents, chacun qui n’est pas encore dans un référentiel mis dans le barycentrique (astropy) sauf demande contraire, rééchantillonnés en conservant le flux sur les points du plus grossier, sur l’intervalle commun à tous, éventuellement mis à l’échelle du premier par le rapport médian, puis combinés par la moyenne pondérée par l’inverse de la variance ou par la médiane | `spec_stack_epochs` |
| **Vitesse radiale** | Sur CANFAR | Mesure la vitesse de chaque spectre par rapport au premier, pour voir si la vitesse d’une étoile change. | Spectres sur une même grille logarithmique, bandes telluriques exclues et continu retiré, corrélés avec le premier, chaque canal pondéré par son σ ; correction barycentrique d’astropy pour ceux qui ne sont pas déjà dans un référentiel ; chaque σ tiré de réalisations Monte-Carlo des erreurs par canal sur les pixels propres à chaque spectre, légèrement lissés, chaque réalisation préparée et mesurée comme les données, ou de la dispersion entre tronçons du spectre quand elle les dépasse nettement | `spec_radial_velocity` |
| **Décalage vers le rouge par gabarit** | Sur CANFAR | Trouve le décalage vers le rouge d'un spectre d'après le quasar, la galaxie ou l'étoile des archives du CADC auquel il ressemble le plus. | Le spectre et une petite bibliothèque de spectres réels du CADC sur une même grille logarithmique, continus retirés et raies fortes adoucies ; l'amplitude optimale de chaque gabarit ajustée à chaque décalage, pondérée par le σ du spectre ; σ d'après la courbure de l'ajustement, ou d'après la dispersion entre tronçons du spectre lorsqu'elle la dépasse nettement, à quoi s'ajoutent les 250 km/s propres à la bibliothèque | `spec_template_redshift` |
<!-- analyses: end -->

**Moments de raie** mesure une raie d’émission sur une ligne de base nulle : sur une raie au-dessus d’un
continu, ou un spectre normalisé, le moment 0 serait celui du continu. Lancez d’abord **Ligne de base**,
puis **Moments de raie** sur son **Spectre soustrait** ; le résultat dit quand les bords de la fenêtre ne
sont pas à zéro, et un spectre normalisé est signalé avant l’exécution. Son σ vient du bruit des canaux,
pris comme indépendant ; avec les **Canaux de la ligne de base**, le σ de l’intensité intégrée tient aussi
compte de l’erreur propre de la ligne de base — **Ce que couvre σ** dans le résultat dit lequel. Aucun ne
tient compte de l’étalonnage, souvent 10 % ou plus, ni de la corrélation entre les canaux d’un spectre
lissé ou rééchantillonné. **Ligne de base** sans fenêtres trouve la raie par écrêtage, et dit ce que
l’écrêtage ne peut pas faire : une ligne de base courbe (ordre 3 ou plus) qui peut suivre une raie large, et
un écrêtage qui ne s’est pas stabilisé. Une fenêtre qui ne contient aucun des canaux du spectre est
signalée, et des fenêtres qui n’en contiennent aucune sont refusées.
