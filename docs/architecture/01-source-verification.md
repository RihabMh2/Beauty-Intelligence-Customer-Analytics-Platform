# 01 — Vérification des sources (schémas, licences, accès, rapprochement)

Date de vérification : 2026-12-30. Toutes les valeurs ci-dessous sont **mesurées** (requêtes HTTP HEAD et
profilage d'échantillons / fichiers complets) sauf mention « estimation ». Scripts : `tools/source_profiling/`.

## 1. Amazon Reviews 2023 (McAuley Lab, UCSD)

| Élément | Constat |
| --- | --- |
| Accès | HTTP public sans authentification : `https://mcauleylab.ucsd.edu/public_datasets/data/amazon_2023/raw/{review_categories,meta_categories}/…jsonl.gz`. Miroir Hugging Face `McAuley-Lab/Amazon-Reviews-2023` (non « gated », dernière modification 2024-12-08). |
| Fraîcheur | **Instantané statique** : avis de mai 1996 à sept. 2023. Fichiers `Last-Modified: 2025-01-16`. Pas de flux incrémental → chargement unique (+ rechargement si nouvelle version). |
| Volumes (mesurés, Content-Length) | `All_Beauty.jsonl.gz` 94,4 Mo ; `meta_All_Beauty.jsonl.gz` 39,9 Mo ; `Beauty_and_Personal_Care.jsonl.gz` 2,96 Go ; `meta_Beauty_and_Personal_Care.jsonl.gz` 711 Mo. Lignes annoncées par le site : All_Beauty 701,5 K avis / 112,6 K items ; Beauty_and_Personal_Care 23,9 M avis / 1,0 M items. Comptage mesuré meta All_Beauty : **112 590 items**. |
| Licence | **Aucune licence explicite** ni sur le site (« Copyright © 2024, McAuley Lab ») ni dans la carte Hugging Face (pas de champ `license`). Citation demandée : Hou et al., 2024, arXiv:2403.03952. → **Risque juridique R1** : usage à valider par le juridique ; par défaut usage interne / démonstration / recherche, pas de redistribution. |
| Données personnelles | `user_id` est un identifiant pseudonymisé mais reste une donnée personnelle au sens RGPD (pseudonyme ≠ anonyme). `text`/`title` peuvent contenir des données libres. |

### Schéma réel — avis (mesuré sur 2 000 lignes)
| Champ | Type observé | Remarque |
| --- | --- | --- |
| rating | float | 1.0–5.0 |
| title, text | string | texte libre |
| images | array<struct> | URLs |
| asin | string | variante ; ≠ parent_asin dans 134/2000 lignes (6,7 %) |
| parent_asin | string | **clé de jointure vers la métadonnée** |
| user_id | string | pseudonyme |
| timestamp | int64 | **millisecondes** Unix (ex. 1588687728923) — la doc dit « unix time » |
| helpful_vote | int | nom réel (la doc mentionne aussi `helpful_votes`) |
| verified_purchase | bool | |

### Schéma réel — métadonnées produit (mesuré)
`main_category` (str), `title`, `average_rating` (float), `rating_number` (int), `features` (array<str>),
`description` (array<str>), `price` (**float ou null** dans le JSONL ; **string** dans le schéma Hugging Face ;
null dans 1625/2000 = 81 % de l'échantillon), `images`, `videos`, `store` (marque/vendeur, vide 10,7 %),
`categories` (**vide dans 100 % de l'échantillon All_Beauty**), `details` (map clé/valeur libre : `Brand` 68 %,
`UPC` 58 %, `Item Form`, `Skin Type`, `Hair Type`, `Scent`, `Item Volume`…), `parent_asin`, `bought_together` (null).

Conséquences : `details` doit être stocké en JSON brut puis extrait en colonnes ciblées ; la hiérarchie de
catégories doit venir d'Open Beauty Facts ou d'une table de mapping maison, pas d'Amazon (All_Beauty).

## 2. Open Beauty Facts

| Élément | Constat |
| --- | --- |
| Accès | Exports publics : JSONL `openbeautyfacts-products.jsonl.gz` (113,7 Mo), CSV TSV `en.openbeautyfacts.org.products.csv.gz` (22,2 Mo), dump MongoDB, Parquet sur Hugging Face (`openfoodfacts/product-database/beauty.parquet`), deltas quotidiens (`/data/delta/index.txt`, 14 derniers jours). API produit par code-barres v2/v3 — **pas pour l'extraction en masse** (scraping bloqué, privilégier les exports). En-tête User-Agent identifiant recommandé (valeur générique, sans données personnelles). |
| Fraîcheur | Exports régénérés **chaque nuit** (Last-Modified mesuré 2026-12-30 01:19 UTC). Les deltas **ne signalent pas les suppressions** → un rechargement complet périodique est requis. |
| Volume mesuré | **86 133 produits**, 86 132 codes distincts (1 doublon). 145 clés JSON de premier niveau. |
| Licence | Base : **ODbL 1.0** ; contenus : **DbCL 1.0** ; images : **CC-BY-SA** (droits tiers possibles). Obligations : attribution (« Contains data from Open Beauty Facts, available under the Open Database License »), **share-alike** pour toute base dérivée utilisée publiquement. |
| Géographie | 1er pays : France 21 713, Allemagne 7 531, États-Unis 6 879, Pays-Bas 4 984, Maroc 4 794. Base **majoritairement européenne**. |

### Taux de remplissage (échantillon 3 000 produits)
code 100 %, product_name 90 %, brands 83 %, categories_tags 54 %, ingredients_text 54 %, quantity 74 %,
labels_tags 30 %, stores 29 %, image_url 0 % dans le JSONL (les URLs d'images se reconstruisent à partir du code).
Longueur de `code` : 13 chiffres (EAN-13) 94,9 %, 8 chiffres (EAN-8) 5,1 %.

## 3. Rapprochement entre sources (mesuré sur fichiers complets)

| Clé | Résultat |
| --- | --- |
| Avis ↔ métadonnée Amazon | `parent_asin` — jointure fiable (clé documentée). |
| Amazon `details.UPC` ↔ OBF `code` (normalisés : chiffres seuls, zéros de tête retirés) | 60 252 items Amazon All_Beauty ont un UPC (53,5 %). **159 seulement trouvent un code OBF : 0,26 % des items avec UPC, 0,14 % de tous les items.** |
| Marque Amazon (`store`) ↔ OBF `brands` (minuscules, exact, échantillons) | 35 marques communes sur 1 536 (Amazon) × 913 (OBF) — ex. Garnier, Nivea, Maybelline, Clinique, Neutrogena. Rapprochement au niveau **marque** possible, à renforcer par normalisation + table de synonymes. |

**Conclusion structurante** : le rapprochement produit-à-produit Amazon ↔ OBF est quasi inexistant (marché US vs
catalogue majoritairement européen). Le modèle ne doit **pas** supposer un produit unique fusionné. Décision :
deux référentiels produit distincts (`amazon_item`, `obf_product`), une **dimension marque conforme**
(`dim_brand`) comme pivot principal, et un pont `bridge_product_match` (barcode exact, confiance = haute) pour
les rares correspondances. Le catalogue vendu par l'enseigne (données générées) sera bâti sur les items Amazon
(qui portent prix et avis) et enrichi par OBF (ingrédients, labels) quand un match existe.

## 4. Données générées (Python)
Customers, Orders, Order items, Inventory, Promotions, Stores, Product price history : n'existent dans aucune
source. Elles seront produites par un générateur déterministe (graine fixée) et **marquées** :
colonne `_source_system = 'synthetic_generator'`, `_generator_version`, `_seed`, label BigQuery
`data_origin=synthetic`, et mention dans le catalogue Dataplex et la documentation. Les clients générés
ne sont **jamais** reliés aux `user_id` Amazon réels (pas de fausse identité attribuée à une personne réelle).

## 5. Risques identifiés à ce stade
- **R1** Licence Amazon Reviews 2023 non précisée → validation juridique avant tout usage commercial/externe.
- **R2** ODbL share-alike : toute base dérivée publiée doit rester ODbL ; attribution dans les rapports Power BI.
- **R3** Rapprochement produit très faible (0,26 %) → analyses croisées avis × ingrédients limitées aux marques.
- **R4** `user_id` Amazon = donnée personnelle pseudonymisée → accès restreint, pas d'export vers Power BI au niveau individu.
- **R5** Amazon est figé à sept. 2023 alors que les données générées couvrent une période récente : à expliciter dans les rapports (pas de corrélation temporelle réelle avis ↔ ventes).
- **R6** Deltas OBF sans suppressions → rechargement complet hebdomadaire.
