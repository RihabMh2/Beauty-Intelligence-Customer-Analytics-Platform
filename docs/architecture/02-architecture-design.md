# 02 — Design d'architecture : Beauty Intelligence & Customer Analytics Platform (GCP)

Statut : **proposé** (v1, 2026-12-30). Aucun déploiement ni coût cloud engagé avant validation explicite.
Entrée : `01-source-verification.md` (schémas, licences et rapprochements mesurés).

## 1. Reformulation du besoin
| Axe | Besoin retenu |
| --- | --- |
| Utilisateurs | Équipes BI (Power BI), analystes produit / marketing / supply, data engineers. |
| Sources | Amazon Reviews 2023 (statique), Open Beauty Facts (quotidien), générateurs Python (7 tables opérationnelles). |
| Volumes | Amazon : 3,7 Go compressés pour Beauty_and_Personal_Care (23,9 M avis, 1 M items) ; 134 Mo pour All_Beauty. OBF : 114 Mo / 86 K produits. Générées : paramétrables (défaut proposé : 200 K clients, 2 M commandes, 50 magasins — **à valider**). |
| Fraîcheur | Batch quotidien (OBF nightly + générateurs) ; Amazon : chargement unique. Disponibilité des marts BI avant **07:00 Europe/Paris**. |
| Sécurité | RGPD (clients générés traités comme réels pour l'entraînement des contrôles ; `user_id` Amazon pseudonyme). Moindre privilège, pas de clé de compte de service. |
| Coût | Budget non communiqué → architecture serverless, paiement à l'usage, sans cluster permanent. |

### Décisions utilisateur (2026-12-30, réponse à la carte de questions)
- **Région : europe-west1** (confirme H1).
- **Périmètre Amazon : All_Beauty dans tous les environnements** (remplace H2) → 701,5 K avis / 112,6 K items, 134 Mo gz.
- **Usage interne / démo uniquement** (confirme H3) — aucune publication externe.
- **GCP** : projet existant nommé « Customer-Analytics-Platform » dans l'organisation fournie ; compte de facturation fourni (identifiant conservé hors dépôt, passé en variable Terraform). **Budget : 100 EUR** (plafond d'alerte ; le compte de facturation est en EUR — décision utilisateur du 2026-12-30, initialement 100 USD). Projet technique : `mercurial-feat-519310-t1`. Déploiement **dev** approuvé le 2026-12-30 ; prod non approuvée.
- Conséquence sur H6 : un **seul projet GCP** ; dev et prod séparés par **datasets suffixés** (`bronze_dev`, `bronze_prod`…) et comptes de service distincts, au lieu de trois projets. VPC-SC et CMEK hors périmètre (coût / organisation à confirmer). L'ID technique du projet (minuscules) reste à vérifier avant tout `plan`.
- Les générateurs démarrent avec des volumes réduits pour tenir le budget (proposition : 20 K clients, 200 K commandes, 20 magasins).

### Hypothèses initiales
- H1 Région **europe-west1** (Belgique), données hébergées dans l'UE.
- H2 Périmètre Amazon : **All_Beauty** en dev/test ; **Beauty_and_Personal_Care** en prod.
- H3 Usage interne / démonstration ; pas de publication externe des données (licence Amazon, ODbL share-alike).
- H4 Power BI Service avec connecteur BigQuery (Import pour les marts agrégés, DirectQuery limité).
- H5 Azure DevOps pour le CI/CD (outillage existant de l'équipe DataOps), Terraform pour l'IaC.
- H6 3 environnements : dev, test, prod — un projet GCP par environnement.

## 2. Diagramme
```
                      ┌──────────────────────── Cloud Scheduler (cron quotidien) ───────────────────────┐
                      ▼                                                                                │
             Cloud Workflows (orchestration, retries, alerting)                                         │
   ┌──────────────┬───────────────┬──────────────────┬──────────────────────┐                          │
   ▼              ▼               ▼                  ▼                      ▼                          │
Cloud Run Job  Cloud Run Job   Cloud Run Job     BigQuery load jobs     Cloud Run Job (dbt build)      │
ingest-amazon  ingest-obf      synthetic-gen     (GCS → bronze)         silver → gold + tests          │
(one-shot)     (full+delta)    (seeded)                                                                │
   │              │               │                                                                    │
   ▼              ▼               ▼                                                                    │
 GCS landing  gs://<env>-bip-landing/{source}/ingest_date=YYYY-MM-DD/  (immuable, versioning, lifecycle) │
   │                                                                                                   │
   ▼                                                                                                   │
BigQuery  bronze_*  (brut, JSON + métadonnées d'ingestion, partitionné par _ingest_date)                │
   ▼   dbt                                                                                             │
BigQuery  silver_*  (typé, dédoublonné, normalisé, PII taggée via policy tags)                          │
   ▼   dbt                                                                                             │
BigQuery  gold_*    (étoile : faits + dimensions conformes, SCD2 produit/prix)                          │
   ▼                                                                                                   │
BigQuery  mart_bi   (vues autorisées / tables agrégées) ──► Power BI (service account dédié)            │
                                                                                                       │
Transverse : Dataplex (catalogue, lignage, qualité), Cloud Logging/Monitoring (alertes → e-mail/Teams), │
Secret Manager, CMEK optionnelle (KMS), VPC-SC optionnel (hors périmètre), Budgets & alertes de facturation ─┘
```

## 3. Composants et flux
| Couche | Contenu | Technologie |
| --- | --- | --- |
| Ingestion Amazon | Téléchargement HTTP streaming → GCS (sans décompression locale), vérification taille/sha, load BigQuery `NEWLINE_DELIMITED_JSON` en colonne `JSON` brute + colonnes clés. Chargement unique idempotent (clé = nom de fichier + Last-Modified). | Cloud Run Job (Python) |
| Ingestion OBF | Quotidien : deltas des 14 jours (`delta/index.txt`) ; **hebdomadaire** : JSONL complet pour gérer les suppressions. Upsert sur `code` + `last_modified_t`. | Cloud Run Job |
| Générateurs | Package Python `synthetic_gen` : graine fixe, paramètres de volume, cohérence référentielle (orders → customers, stores, products issus de silver Amazon), marquage `_source_system='synthetic_generator'`, `_generator_version`, `_seed`. Sortie Parquet → GCS. | Cloud Run Job |
| Bronze | 1 table par source/entité, append-only, `_ingest_ts`, `_source_file`, `_source_system`, `_license`. | BigQuery |
| Silver | Typage (timestamp ms → TIMESTAMP), dédoublonnage, extraction `details.Brand/UPC/…`, normalisation marque & code-barres, tags RGPD. | dbt Core (BigQuery adapter) |
| Gold | `fct_review`, `fct_order_line`, `fct_inventory_snapshot`, `fct_price_history`, `fct_promotion_exposure` ; `dim_product_amazon`, `dim_product_obf`, `dim_brand`, `dim_category`, `dim_customer`, `dim_store`, `dim_date`, `dim_promotion` ; `bridge_product_match`. | dbt |
| Exposition | `mart_bi` : vues autorisées et agrégats (ventes, satisfaction, stock, prix/promo), RLS par pays/magasin si besoin. | BigQuery + Power BI |

## 4. Décisions clés (options → décision → pourquoi)
| # | Sujet | Options | Décision | Justification |
| --- | --- | --- | --- | --- |
| D1 | Orchestration | Composer 2 / Cloud Workflows + Scheduler / Dataform workflows | **Cloud Workflows + Scheduler** | Batch quotidien à ~5 étapes ; Composer impose un environnement permanent (coût fixe mensuel de plusieurs centaines d'USD — *estimation*, cf. page tarifs Composer). Réévaluer si > 20 DAGs ou dépendances complexes. |
| D2 | Transformation | dbt Core / Dataform / Dataflow | **dbt Core sur Cloud Run Job** | Tout est SQL-able dans BigQuery ; dbt apporte tests, docs, snapshots SCD2 et est la compétence de l'équipe. Dataflow inutile sans streaming ni gros ETL hors BQ. |
| D3 | Calcul ingestion | Dataflow / Dataproc / Cloud Run Jobs | **Cloud Run Jobs** | Fichiers ≤ 3 Go, tâches I/O ; facturation à la seconde, zéro cluster. |
| D4 | Format bronze | Colonnes typées / JSON natif BigQuery | **JSON natif + clés extraites** | Schémas Amazon `details` et OBF (145 clés) variables : évite les ruptures de chargement ; typage en silver. |
| D5 | Rapprochement produit | Fusion produit unique / référentiels séparés + marque conforme | **Référentiels séparés + `dim_brand` + `bridge_product_match`** | Match barcode mesuré à 0,26 % : une fusion produirait un faux référentiel. |
| D6 | Streaming commandes | Pub/Sub temps réel / batch | **Batch (phase 1)** ; Pub/Sub en option phase 2 | Aucune exigence de latence < jour exprimée ; les commandes sont générées. |
| D7 | Tarification BQ | On-demand / Editions (slots) | **On-demand + quotas par projet/utilisateur** | Volumes faibles (dizaines de Go) ; passer en Editions si > ~ 400 To scannés/mois (*seuil estimé*). |
| D8 | Chiffrement | Google-managed / CMEK | **Google-managed par défaut, CMEK en prod si exigé** | CMEK ajoute coût KMS et exploitation ; à décider avec la sécurité. |
| D9 | Historique | Snapshots full / SCD2 | **SCD2 (dbt snapshots)** sur produit OBF, prix, promotions, magasins | Analyse prix/promo dans le temps. |

## 5. Modèle de données (gold, grain)
- `fct_review` : 1 ligne par avis (parent_asin, date, rating, verified, helpful_vote, longueur texte) — `user_id` remplacé par `reviewer_sk` (hash salé, sel dans Secret Manager).
- `fct_order_line` : 1 ligne par article de commande (order_id, line_no, product, store, customer, date, qty, prix unitaire, remise, montant net).
- `fct_inventory_snapshot` : 1 ligne par produit × magasin × jour (stock disponible, en commande, rupture O/N).
- `fct_price_history` : SCD2 prix par produit (valid_from/valid_to).
- `fct_promotion_exposure` : produit × promotion × jour.
- Dimensions conformes : `dim_brand` (pivot inter-sources), `dim_product_amazon`, `dim_product_obf`, `dim_category` (mapping maison depuis OBF `categories_tags` + `details` Amazon), `dim_customer` (synthétique, PII taggées), `dim_store`, `dim_date`, `dim_promotion`.
Partitionnement par date d'événement, clustering sur `brand_sk`, `product_sk`, `store_sk`.

## 6. Sécurité
- Comptes de service par fonction : `sa-ingest`, `sa-dbt`, `sa-generator`, `sa-powerbi`, `sa-cicd` ; **Workload Identity Federation** pour Azure DevOps (aucune clé JSON).
- IAM au niveau dataset : bronze/silver lisibles uniquement par data engineering ; Power BI ne lit que `mart_bi`.
- Policy tags Data Catalog (`pii_direct`, `pii_pseudonymous`) + masquage dynamique sur e-mail/téléphone/adresse clients générés et `reviewer_sk`.
- VPC Service Controls : **hors périmètre** (décision utilisateur, projet unique sans organisation confirmée — voir §0). Module `infra/optional/vpc_sc` conservé, désactivé par défaut ; à réévaluer si une organisation GCP et un projet prod séparé sont créés. Accès privé Google pour Cloud Run.
- Logs d'audit Data Access activés sur BigQuery prod. Aucune donnée personnelle dans les logs applicatifs.
- RGPD : procédure d'effacement (clients générés) via table de suppression + rebuild dbt ; rétention bronze 400 jours (lifecycle GCS + expiration partition).

## 7. Qualité et observabilité
- Tests dbt : unicité/non-null des clés, relations FK, `accepted_values` (rating 1–5), fraîcheur des sources, volumétrie vs J-1 (±30 %), cohérence `order_total = Σ lignes`.
- Contrôles d'ingestion : taille/sha/compte de lignes, quarantaine des lignes JSON invalides.
- Dataplex : catalogue, lignage, scans qualité sur gold.
- Monitoring : alertes sur échec Workflows/Cloud Run, retard de fraîcheur (SLO), coût BQ journalier anormal, budget.

## 8. Fiabilité — objectifs (proposés, à confirmer par la DRE)
| Indicateur | Cible |
| --- | --- |
| Fraîcheur marts BI | prêts à 07:00 Europe/Paris, 95 % des jours/mois |
| Succès pipeline quotidien | ≥ 99 % des runs (après retries) |
| RPO | 24 h (bronze immuable + time travel BigQuery 7 j + GCS versioning) |
| RTO | 4 h (rejouer depuis GCS landing + `dbt build --full-refresh` ciblé) |
Replay : tout run est paramétré par `ingest_date` ; bronze append-only permet de reconstruire silver/gold. Rollback : déploiements versionnés (tag image Cloud Run + tag dbt), time travel / snapshots de tables pour restaurer gold.

## 9. Coûts — postes principaux (*estimations*, prix catalogue GCP publics, à confirmer via le Pricing Calculator)
- Stockage BigQuery : quelques dizaines de Go par environnement (Amazon B&PC décompressé estimé 15–25 Go) ; prix catalogue stockage logique actif ≈ 0,02 USD/Go/mois.
- Requêtes BigQuery on-demand : prix catalogue 6,25 USD/To scanné ; maîtrisé par partitionnement, clustering, quotas et marts agrégés en Import Power BI.
- Cloud Run Jobs / Workflows / Scheduler : quelques minutes de calcul par jour.
- GCS : < 10 Go par env. + classes Nearline après 30 j.
- Poste à surveiller : rafraîchissements DirectQuery Power BI → privilégier Import.
Contrôles : budgets + alertes par projet, quotas `maximum_bytes_billed` sur dbt et `sa-powerbi`, labels `env/domain/data_origin`.

## 10. Risques
R1–R6 de `01-source-verification.md`, plus :
- R7 Volume Beauty_and_Personal_Care (2,96 Go gz) : temps de chargement / mémoire Cloud Run → upload streaming, load BQ direct depuis GCS.
- R8 Réalisme des données générées : distributions à calibrer sur Amazon (prix, popularité par marque) ; documenter les limites.
- R9 Dépendance à des hébergeurs académiques/communautaires (UCSD, OBF) : copie immuable en GCS landing.

## 11. Migration
Pas de système existant à remplacer (projet greenfield) → pas de plan de migration.

## 12. Découpage en tâches
Voir `03-task-breakdown.md`.
