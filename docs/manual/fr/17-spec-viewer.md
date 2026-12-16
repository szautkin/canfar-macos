# Visionneuse Spec

La Visionneuse Spec est l’endroit où l’on ouvre et regarde des spectres : un spectre extrait de HST ou de
JWST, un produit ESPaDOnS, une image à une dimension, ou une table que vous avez écrite vous-même. Elle
fonctionne sans connexion. Ouvrez-la depuis sa tuile de l’accueil, ou par **Aller ▸ Visionneuse Spec**
(⌘9).

Ce que l’on mesure sur les spectres — le profil d’une raie, le continu, des époques empilées, des vitesses
radiales, un décalage vers le rouge — s’exécute sur CANFAR, dans [Analyse à distance](18-remote-analysis.md) :
un fichier que vous regardez ici va dans l’un de ses projets avec [Ajouter au projet](#dans-un-projet).

## Ouvrir un spectre

- **Ouvrir…** sur l’écran de départ, ou déposez-y un fichier. L’écran de départ liste aussi les spectres
  ouverts récemment (**OUVERTS RÉCEMMENT**) ; cliquez sur l’un d’eux pour le rouvrir.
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
  - les tables CSV et ECSV ;
  - chacun de ceux-ci compressé avec gzip (`.fits.gz`, `.csv.gz`), lu décompressé.

Un fichier qui ne contient aucun spectre le dit, et rien d’autre ne change. Un fichier ouvert depuis un
autre écran s’ouvre ici pour être regardé, quel que soit le projet ouvert dans Analyse à distance : rien
n’est demandé.

## Les sources

Chaque fichier ouvert est une source dans la liste de gauche ; celle qui est sélectionnée est
affichée. Le menu d’une source a **Fermer**, **Ajouter au projet** quand vous êtes connecté (voir
[Dans un projet](#dans-un-projet)), et **Afficher dans le Finder**, qui montre son fichier.

Certains fichiers contiennent plus d’un spectre. Un produit ESPaDOnS en contient quatre : normalisé
ou non, chacun avec ou sans la correction automatique des longueurs d’onde. Un fichier `e` de SPIRou en
contient deux par fibre — divisé par son blaze, la vue plate sur laquelle il s’ouvre, et tel qu’extrait —,
la fibre scientifique, AB, en premier. Ses longueurs d’onde sont dans le vide, comme mesuré sur les raies
K I et Al I de Gl 251 (elles s’accordent dans le vide, et seraient décalées de 82 km/s dans l’air), et il est
tel qu’observé : sa BERV n’est pas appliquée, et **Source** le dit.
**Spectre** choisit celui qui est affiché.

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

## Ce que le fichier ne dit pas

Le panneau **Source** dit, pour chaque spectre, ce qui est pris de son fichier, et vous pouvez dire ce
que le fichier ne dit pas, ou dit à tort : **Longueurs d’onde** (air ou vide), **Unité de l’axe**
(quand Verbinal l’a supposée), **Référentiel** (tel qu’observé, héliocentrique ou barycentrique) et, pour
la photométrie, **Magnitudes** (AB). Chacun dit d’où il vient : du fichier, supposé (une hypothèse de
Verbinal), **Vous l’avez dit**, ou **Vous l’avez dit ; le fichier dit autre chose**. Ce que vous dites ne
change jamais le fichier. Il va avec le fichier dans un projet (plus bas), où chaque analyse qui s’y
exécute dit qu’elle l’a utilisé.

Une table de photométrie dont les magnitudes ne disent pas leur système n’est pas ouverte : son message
a **Ces magnitudes sont AB**, qui l’ouvre avec cela dit par vous. Les magnitudes Vega ne sont pas prises,
car le point zéro de chaque bande devrait être deviné.

## Dans un projet

Quand vous êtes connecté, la source sélectionnée a **Ajouter au projet**, dans son volet **Source** et
dans le menu de sa ligne : le fichier va dans un projet d’[Analyse à distance](18-remote-analysis.md), avec
ce que vous en avez dit et le spectre affiché. Le projet renvoie au fichier là où il est : rien n’est
déplacé ni copié.

- Avec un projet ouvert dans Analyse à distance, **Ajouter à « … »** l’y ajoute. La Visionneuse Spec
  reste à l’écran, et le bouton dit alors **Dans « … »** : il montre le fichier dans Analyse à distance.
- **Ouvrir un projet avec lui** liste les projets : celui que vous choisissez s’ouvre dans Analyse à
  distance, avec le fichier.
- **Nouveau projet avec lui…** commence un projet dans Analyse à distance qui le contient.

Déconnecté, Ajouter au projet n’est pas affiché, et rien d’autre ne change.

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
(« Lissé par Hanning »). C’est pour l’œil seulement : les données d’Exporter, le `get_spectrum` des
assistants et les analyses d’[Analyse à distance](18-remote-analysis.md) prennent le spectre tel qu’il a
été lu.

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
Une marque reste sur sa raie dans toute unité.

Un spectre dont le fichier ne nomme aucun repos, le plus souvent optique, reçoit un axe de vitesse à partir
d’une raie que vous marquez : le bouton jauge d’une marque de raie dans **Marques** affiche l’axe en km/s à
partir d’elle. Le repos est la position de la marque dans le milieu propre du spectre, donc aussi pour un
spectre dans l’air ; le menu offre alors ses conventions et référentiels, nommés « depuis Hα ».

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

- Elle commence sur ce que montre le graphique : la **Vue à l’écran**, telle que vous l’avez agrandie, flux
  compris, ou le **Spectre entier** quand vous ne l’avez pas agrandie. Vous pouvez choisir à la place la
  **Bande sélectionnée**, ou **Autour** de la marque mise en évidence (une bande avec sa largeur de nouveau
  de chaque côté ; une raie avec ±0,5 % de sa longueur d’onde, ±1 500 km/s).
- Une **Figure** est le graphique tel que vous le voyez — ses unités, sa bande ±1σ, la bande que vous avez
  sélectionnée, et chaque marque avec son étiquette ; les étiquettes trop proches pour l’écran, que vous
  séparez en agrandissant, y sont toutes écrites — sur la
  planche qu’a la figure de chaque visionneuse : l’objet, l’instrument, le fichier et quand la figure a été
  faite en haut ; en dessous, une légende de ce qu’elle montre du spectre (la région et son intervalle),
  l’unité de flux, le nombre de points, la bande sélectionnée, la date d’observation, le pouvoir de
  résolution, l’air ou le vide,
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
