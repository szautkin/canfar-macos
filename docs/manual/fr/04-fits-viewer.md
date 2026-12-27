# Visionneuse FITS

La Visionneuse FITS affiche les images et les spectres FITS, rapidement, avec les coordonnées célestes
(WCS) de chaque pixel. Elle lit les images simples, les fichiers à plusieurs extensions, les fichiers
compressés (`.fz`) et les tables qui contiennent un spectre. Un fichier compressé avec gzip s’ouvre aussi,
un `.fits.gz` ou un fichier qu’une archive garde compressé sous son nom `.fits` : Verbinal le lit
décompressé, et le fichier lui-même ne change jamais. Elle fonctionne sans connexion.
Ouvrez-la depuis sa tuile de l’accueil, ou par **Aller ▸ Visionneuse FITS** (⌘3).

![La Visionneuse FITS avec une image ouverte](../images/fr/04-fits-viewer/fits-viewer.png)

1. Les onglets, un par fichier, et **Nouvel onglet** (⌘T).
2. **Lier le réticule** : le réticule suit la même position céleste dans chaque onglet.
3. **Synchroniser le zoom** : chaque onglet montre la même portion de ciel.
4. **Blink** : alterne deux onglets.

En dessous, le panneau latéral contient les extensions du fichier, les réglages d’affichage, et les
boutons **Ouvrir**, **En-tête**, **Signets** et **Marques**. L’image occupe le reste, avec une barre
en dessous.

## Ouvrir un fichier

- **Ouvrir** (ou **Ouvrir un fichier FITS…** dans un onglet vide) choisit un ou plusieurs fichiers sur votre Mac.
- Glissez un ou plusieurs fichiers FITS sur la visionneuse.
- Sans fichier ouvert, la visionneuse liste les fichiers ouverts récemment (**OUVERTS RÉCEMMENT**) ;
  cliquez sur l’un d’eux pour le rouvrir. Le panneau latéral des réglages apparaît une fois un fichier
  ouvert.
- Depuis [Recherche](03-research.md) (**Ouvrir dans la Visionneuse FITS**), depuis
  [Stockage](09-storage.md), ou depuis le
  [navigateur de fichiers](01-getting-started.md#le-navigateur-de-fichiers).

Un fichier à trois axes, comme un cube spectral, demande d’abord : **Ouvrir comme…**
**Visionneuse FITS (2D)** ou **Visionneuse Cube (3D)** (voir [Visionneuse Cube](05-cube-viewer.md)).

### Onglets

Chaque fichier s’ouvre dans son propre onglet ; un fichier déjà ouvert revient au premier plan. ⌘T ouvre
un onglet vide, où s’ouvre le fichier suivant. ⌘W, ou le × d’un onglet, le ferme, et le fichier que vous
regardiez avant revient. ⌃⇥ et ⌃⇧⇥ passent au fichier suivant et au précédent.

Un onglet indique quand son fichier s’ouvre encore, ou ne s’est pas ouvert. Deux fichiers de même nom
montrent aussi leur dossier, sur le Mac ou dans Stockage. Quand les onglets ne tiennent pas tous, la barre
garde en vue celui du premier plan, et **Tous les fichiers ouverts**, à sa droite, les liste tous. Un clic
droit sur un onglet propose **Fermer l'onglet**, **Fermer les autres onglets** et **Afficher dans le Finder**.

## L’affichage

Le panneau latéral, de haut en bas :

- **HDU** : les extensions du fichier, avec la taille de chaque image ou le nom de chaque table.
  Cliquez sur l’une pour l’afficher.
- **Étirement** : comment les valeurs deviennent de la luminosité : **Linear**, **Log**, **Sqrt**,
  **Squared** ou **Asinh** (ces noms restent en anglais). Quand le panneau est trop étroit pour les
  cinq côte à côte, ils forment un menu.
- **Palette** : **Grayscale**, **Inverted**, **Heat**, **Cool**, **Viridis**, **Inferno**, **Magma**
  ou **Plasma**.
- **Coupes** : les valeurs affichées du noir au blanc, avec les curseurs ou les champs **Min** et
  **Max**. **Auto** les règle d’un peu sous le fond jusqu’au début du pour cent le plus brillant.
- **Réticule**, **Aller à** et **Zoom** : voir plus bas.
- **Exporter une figure…** et **Sélectionner une zone** : voir [Figures](#figures).

Un fichier sans WCS standard affiche **WCS approximatif** : ses coordonnées sont estimées et peuvent
être imprécises. Une image dont tous les pixels ont la même valeur affiche une plage de 0 à 1.

## Se déplacer dans l’image

- **Zoom** : de **25%** à **800%**, **Ajuster** (l’image entière), **1:1** (un pixel de l’image par
  pixel d’écran), et **N** (**Nord en haut** : tourne l’image pour mettre le nord en haut et l’est à
  gauche, en la gardant entière). Le menu **Présentation** contient **Agrandir** (⌘+), **Réduire**
  (⌘−), **Taille réelle** (⌥⌘1) et **Ajuster à la fenêtre** (⌥⌘0). Pincez ou faites défiler sur le
  trackpad pour zoomer et vous déplacer, ou tapez un pourcentage dans le champ de zoom en bas à droite
  et appuyez sur Retour.
- La barre sous l’image montre **RA**, **Déc** et la **Valeur** du pixel sous le pointeur, ainsi que la
  taille de l’image et l’échelle des pixels.

### Le réticule

Cliquez sur l’image pour placer le réticule. Le panneau montre alors son **RA**, sa **Déc** et sa
valeur :

- **Copier** copie les coordonnées.
- **Effacer** (Échap) retire le réticule.
- **Rechercher ici** (⇧⌘L) porte cette position dans [Rechercher](02-search.md) : la cible du formulaire
  devient cette position, prête pour choisir un rayon ou des collections, puis **Rechercher**. Il faut un
  WCS.

**Aller à** place le réticule sur une position que vous tapez : **AD** et **Déc**, en degrés ou en
sexagésimal, puis **Aller**. Une position hors de l’image le signale.

### L’en-tête et les informations de l’image

**En-tête** montre, dans le panneau latéral, un résumé de l’image (**Dimensions**,
**Plage de pixels**, **WCS**, **Échelle**, **Centre**, **Orientation**, **Champ de vue**) et toutes les
cartes de l’en-tête, avec **Filtrer les mots-clés…** pour en trouver une.

### Signets

**Signets** garde les positions où vous voulez revenir. Placez le réticule, tapez un
**Libellé (facultatif)**, et enregistrez-le. Chaque signet a **Aller à** et **Supprimer**. Avec
**Signets du ciel** activé dans [Réglages ▸ Stockage](14-settings.md#stockage), ils suivent leur fichier
sur vos autres appareils, comme les marques.

## Comparer des images

Avec deux onglets ou plus :

- **Lier le réticule** : placer le réticule dans un onglet le met à la même position céleste dans les
  autres, grâce à leur WCS. Si un onglet n’a pas de WCS exact, ou montre une autre partie du ciel, une
  note le dit.
- **Synchroniser le zoom** : chaque onglet montre la même taille angulaire de ciel.
- **Blink** (⇧⌘B) : alterne l’onglet courant avec un autre. **Pause** et **Reprendre** (Espace),
  **A** et **B** pour afficher l’une des deux (← et →), un curseur pour l’intervalle (de 0,5 à
  5 secondes), et **Arrêter** (Échap). Les images sans WCS alternent sans être alignées.

## Marques

![Une marque sélectionnée sur l’image, avec ses poignées](../images/fr/04-fits-viewer/fits-mark.png)

Les marques sont vos annotations sur une image : cercles, rectangles, légendes avec un trait, et texte.
Verbinal les garde pour chaque fichier (et chaque extension) ; rouvrez le fichier et elles sont là. Avec
**Marques sur les images** activé dans [Réglages ▸ Stockage](14-settings.md#stockage), les marques d’un
fichier de Recherche ou de votre stockage sont sur chaque appareil où vous vous connectez ; celles d’un
fichier de ce Mac seulement restent ici.

Ouvrez **Marques** dans le panneau latéral :

1. Activez **Dessiner**, choisissez une **Forme** (**Cercle**, **Rectangle**, **Légende** ou
   **Texte**), puis cliquez ou faites glisser sur l’image.
2. Faites glisser la forme pour la déplacer, une poignée pour la redimensionner ; double-cliquez pour
   la renommer.
3. Mettez en forme la marque sélectionnée : **Couleur**, gras (**G**), taille du libellé, et épaisseur
   du contour.

Le panneau liste toutes les marques, avec **Filtrer les marques…**. **Exporter** les enregistre en
**Régions DS9…** ou en **JSON…** ; **Tout effacer** les retire toutes de cette image, après
confirmation.

Clic droit sur une marque : **Modifier le libellé**, **Copier la position**,
**Centrer sur la marque**, **Rechercher ici**, **Exporter une figure autour de la marque…**,
**Exporter les marques en régions DS9…**, **Exporter les marques en JSON…** et
**Supprimer la marque** (⌫).

## Spectres

![Un spectre tiré d’une table](../images/fr/04-fits-viewer/fits-spectrum.png)

Une table qui contient un spectre, comme un fichier HST `x1d`, s’ouvre en graphique : le flux en
fonction de la longueur d’onde, avec leurs unités, et une bande ±1σ d’après la colonne d’erreur
quand il y en a une. Les fichiers à plusieurs ordres les tracent tous. **Exporter la figure**
enregistre le graphique en **PNG 2×**, **PNG 4×** ou **PDF…**.

## Figures

![Exporter la figure](../images/fr/04-fits-viewer/fits-export.png)

**Exporter une figure…** produit une figure de publication de l’image, avec un aperçu.

Pour une figure d’une partie de l’image, activez **Sélectionner une zone**, à côté de **Exporter une
figure…**, et tracez un cadre sur cette partie. Quand vous relâchez, **Exporter la figure** s’ouvre
dessus, et **Sélectionner une zone** se désactive. Vous pouvez aussi glisser avec ⌘ à tout moment,
sans l’activer. **Échap** la désactive sans rien sélectionner. Le cadre est ramené aux pixels entiers
de l’image.

| Réglage | Choix |
|---|---|
| **Région** | **Image entière**, **Vue à l'écran**, **Autour de** une marque, ou **Zone sélectionnée** après en avoir sélectionné une |
| **Thème** | **Journal clair** ou **Cockpit sombre** |
| **Police** | **Sans**, **Mono** ou **Serif** |
| **Couleur du texte** | **Auto**, **Blanc**, **Noir**, **Cyan** ou **Ambre** |
| **Échelle du texte** | Un curseur |
| **Annotations (en-tête + légende)** | Un en-tête — l’objet, l’instrument, le fichier et quand la figure a été faite — une légende de ce qu’elle montre, et d’où viennent les données — l’observation de CADC et son identifiant d’éditeur pour un fichier de Recherche, votre stockage CANFAR ou ce Mac, avec le programme quand le fichier le nomme — terminée par « Exporté depuis Verbinal » |
| **Marques** | Vos marques sur la figure |
| **Arrière-plan transparent** | Pour une figure posée sur autre chose |

Puis **PNG 2×**, **PNG 4×** ou **PDF…**. Les figures sont enregistrées dans votre dossier
Téléchargements, sous un nom qui porte la date et l’heure.

## Ce qu’un assistant peut faire ici

Il peut ouvrir des fichiers, changer d’onglet et d’extension, régler l’étirement, la palette, les
coupes et le zoom, mettre le nord en haut, aller à une position, lire les valeurs des pixels et
l’en-tête, enregistrer des signets, alterner et lier les onglets, chercher au réticule, dessiner,
modifier et exporter des marques, lire les spectres, et exporter des figures — d’un cadre de pixels
aussi. Il peut activer **Sélectionner une zone** pour que vous traciez le cadre. Il voit l’image comme
vous.
