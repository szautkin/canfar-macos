# Analyse à distance

Analyse à distance est l’endroit où l’on mesure des spectres, des images et des tables de photométrie : le
profil d’une raie, le continu, des époques empilées, des vitesses radiales, un décalage vers le rouge.
Chaque analyse s’exécute sur CANFAR, dans votre propre session de calcul, et est gardée dans un projet
avec ce sur quoi elle a tourné. Elle est verrouillée tant que vous n’êtes pas connecté. Ouvrez-la depuis
sa tuile de l’accueil, ou par **Aller ▸ Analyse à distance**.

Son écran est celui de la Visionneuse Spec, avec un projet : la barre du projet et ses sources à gauche, le
graphique, et le **Source · Analyses · Projet** du panneau latéral. Son graphique, ses raies, ses marques
et son **Exporter…** sont ceux de la Visionneuse Spec, tout comme ce que son volet **Source** dit d’un
fichier : voir [Visionneuse Spec](17-spec-viewer.md).

## Les projets

Un projet garde des spectres étudiés ensemble — et aussi des images et des tables de photométrie —,
et la façon dont ils sont affichés : leurs unités, les listes de raies et z, et celui qui est
sélectionné. Il s’enregistre à mesure que vous les changez : le badge à côté de son titre dit quand
il a été enregistré. Un enregistrement qui prend plus d’une seconde est sur la barre d’activité en bas
de la fenêtre pendant qu’il a lieu ; celui qui échoue, ou qui attend votre stockage, y reste avec
**Réessayer**, et un signe d’avertissement s’affiche à côté du titre. Il renvoie à chaque fichier là où il est :
rien n’y est déplacé ni copié, et retirer un fichier du projet ne le supprime jamais. Les marques n’y
sont pas copiées non plus : elles restent avec chaque fichier, qui montre ainsi ses marques dans tout
projet, et hors de tout projet.

- **Où il est gardé.** D’abord dans votre stockage CANFAR, dans `Verbinal-Analysis/<dossier>/project.json` :
  il s’ouvre sur tout Mac où vous vous connectez, et hors ligne sur celui-ci, depuis la copie de ce Mac.
  Sur ce Mac quand vous le choisissez, et quand votre compte n’a pas de stockage CANFAR. Analyse à
  distance le dit une fois ; ensuite, un badge d’ordinateur portable à côté du titre du projet le dit. Un badge de nuage signifie le stockage.
- **Sans projet**, Analyse à distance offre **Nouveau projet…** et **Ouvrir un projet**.
- **Nouveau projet…** : son titre et où il est gardé. Il commence vide. Avec des fichiers ouverts, on
  vous demande **Ajouter ce qui est ouvert à « … » ?** — **Ajouter**, ou **Commencer vide**, qui les
  ferme ; leurs fichiers restent où ils sont.
  - **Un titre est celui d’un seul projet.** Un titre comme celui d’un autre projet, quelle que soit sa
    casse, est refusé, et le même titre avec la date du jour est proposé. Son dossier est le titre tel
    que le stockage CANFAR prend un nom (« NGC 6720 North » dans `NGC_6720_North`), avec l’heure ajoutée
    quand ce dossier est pris.
- **Un projet ouvert montre ses sources**, même aucune : sa liste à gauche, avec **Ajouter une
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
    ou ce Mac. Ses sources sont listées tout de suite, chacune avec **Ouverture…** et un indicateur
    jusqu’à ce que son fichier soit lu, et la source sélectionnée est celle que le projet avait
    sélectionnée.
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

## Les sources

Les sources d’un projet y entrent par **Ajouter une source**, sous sa liste :

- **Depuis ce Mac…** ajoute un fichier aussitôt, tout comme un fichier déposé sur Analyse à distance.
- **Depuis Recherche** et **Depuis le stockage** vous y emmènent : ouvrez le fichier dans la Visionneuse
  Spec pour le regarder, puis **Ajouter au projet** l’y place (voir
  [Dans un projet](17-spec-viewer.md#dans-un-projet)).

Un fichier ouvert depuis un autre écran s’ouvre dans la Visionneuse Spec, jamais dans le projet : rien
n’est demandé.

Le menu d’une source a **Retirer du projet** : le fichier sort du projet et n’est jamais supprimé, et
**Édition ▸ Annuler** le remet tel qu’il était. **Afficher dans le Finder** montre son fichier.

**Supprimer…**, en dessous, est le fichier lui-même, et demande d’abord. Il nomme les autres projets
qui renvoient au fichier — ils le gardent, affiché comme introuvable — et qui le
supprime : un fichier que seul ce Mac a va à la Corbeille (et hors du projet) avec **Placer dans la
Corbeille** ; un fichier que Recherche garde y est supprimé, selon les règles de Recherche
(**Afficher dans Recherche**) ; un fichier de votre stockage est supprimé dans Stockage, qui demande
d’abord (**Afficher dans Stockage**).

## Analyses

Une analyse mesure quelque chose sur les spectres ouverts, et dit à quel point s’y fier. Chacune
s’exécute sur CANFAR : le code d’analyse de Verbinal, sur l’image de calcul que vous choisissez, dans
votre session de calcul et sur votre allocation. Rien ne s’en exécute sur ce Mac, et chaque exécution est
gardée, avec tout ce avec quoi elle a tourné, pour être relue, modifiée et relancée. **Source · Analyses · Projet**,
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
  vôtres : **Laisser de côté** d’après les marques de bande du spectre, celles dans la bande quand
  l’exécution porte sur elle ; et le **rms par canal** et les **Canaux de la ligne de base** de **Moments de
  raie** d’après l’exécution de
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
  Normaliser le continuum — a **Ouvrir comme source** : il entre aussitôt dans le projet et s’affiche, le
  spectre que l’exécution a produit d’abord, puis les autres qu’il contient (chaque époque ; le spectre
  tel que lu et son continuum), à mesurer comme toute source. Appuyé de nouveau, il affiche celui qui y
  est déjà. Le projet renvoie au produit là où l’exécution l’a gardé. Son volet **Source** indique
  **Produit par** : l’analyse, l’exécution et ses sources.
- Tant que l’axe affiche une vitesse, le **Résultat** d’un ajustement donne, sous ses valeurs dans l’unité
  des données, ce que rapporte un radioastronome : le centre en vitesse, la largeur à mi-hauteur et les σ
  en largeurs de vitesse, et le flux de la raie en intensité intégrée, par exemple en K km/s. Une bande
  choisie, ou un centre saisi, sur un axe de vitesse va à une exécution dans l’unité propre du spectre.

### Exécutions

Chaque exécution est gardée dans le projet, dans `runs/<id>/` : sa demande, les spectres sur lesquels
elle a tourné, son résultat et `run.json`, son relevé. **Exécutions** les liste, une qui a échoué aussi,
chacune avec ce qu’elle a trouvé, comme le centre d’une raie. Choisissez-en une pour la lire dans
**Résultat** ; **Supprimer l’exécution…** la supprime avec ses produits ; **Exporter toutes les
exécutions…** écrit toutes les exécutions terminées d’une analyse en un tableau, une ligne chacune. **Exécuter**
exécute toujours : une exécution antérieure des mêmes spectres et valeurs reste dans **Exécutions**, à
côté de la nouvelle.

### Ce qu’une exécution prend du fichier

Une exécution prend chaque spectre tel que son volet **Source** le dit, avec ce que vous avez dit que le
fichier ne dit pas (voir [Ce que le fichier ne dit pas](17-spec-viewer.md#ce-que-le-fichier-ne-dit-pas)).
Ce que vous dites est gardé avec le spectre dans le projet ; une exécution dit qu’elle l’a utilisé, et une
exécution avec un autre fait est une nouvelle exécution.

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

**Ajuster le profil de raie** trouve les raies de lui-même. Ne saisissez des **Centres de départ** que s’il
s’arrête sur la mauvaise : l’ajustement part alors de là.

**Décalage vers le rouge par gabarit** dit quand sa réponse est à revoir. Sa bibliothèque ne va pas plus loin
que ses spectres : un décalage est essayé là où un gabarit couvre la moitié de votre spectre, et le résultat
dit d’où à où, quand c’est moins que ce que vous avez demandé. Sur un court intervalle de l’ultraviolet, la
bibliothèque est mince, et une seule raie forte peut être prise pour une autre : confirmez ce décalage avec
une raie que vous connaissez, ou utilisez un spectre plus long.
