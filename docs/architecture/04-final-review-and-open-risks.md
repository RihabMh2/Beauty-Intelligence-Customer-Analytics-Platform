# 04 — Revue finale de l'architecte et risques ouverts (2026-12-30)

Périmètre de cette étape : conception, construction et tests **locaux**. Aucun déploiement, aucun coût cloud.

## Résultat
| Tâche | Verdict QC (`qa/test-report.md`) | Revue architecte |
| --- | --- | --- |
| RIH-3 ingestion / générateur / dbt | PASS avec réserves | Conforme au design. |
| RIH-4 + RIH-10 Terraform / CI/CD | PASS avec réserves | Conforme aux décisions utilisateur : un seul projet, budget 100 USD, All_Beauty. |
| RIH-5 SLO / runbooks | PASS avec réserves | Documenté. Le rollback n'a pas été testé. |
| RIH-6 KPI / Power BI | PASS avec réserves | 69 KPI couvrent les 7 besoins. |
| RIH-11 + RIH-12 `mart_bi` | Gate FAIL sur D-1, puis corrigé | D-1 corrigé (commit c79462a). Vérifié par l'architecte : `dbt build --select dim_brand+` sur une copie de la base QC run2 donne **PASS 137/137**, dont `unique_mart_dim_brand_brand_key`. Le build complet 252/252 n'a pas été relancé par l'architecte. |

## Décisions de l'architecte sur les points QC
- **D-4 (moindre privilège)** : accepté pour la démo. Suivi : remplacer `storage.objectAdmin` de `sa-ingest` par `objectCreator` + `objectViewer` avant la production.
- **D-5 (VPC-SC optionnel)** : accepté, en cohérence avec le budget de 100 USD et l'usage interne.
- **D-2 (8 formules KPI vides)** : cosmétique, à compléter par l'analyste avant la construction du rapport.
- **D-3 (documentation non alignée)** : `docs/reliability/runbook-rollback.md` cite encore un `terraform.tfvars` par environnement ; la racine unique est `infra/environments/platform`. `docs/architecture/` et `tools/source_profiling/` ne sont pas encore commités.

## Non prêt pour la production (verdict DRE, `docs/reliability/readiness.md`)
- G1 : pas d'alerte de retard à 07:00.
- G2 : RTO non mesuré sur GCP. Il faut une répétition en dev, avec coût cloud et accord utilisateur.
- G5 : pas de Dockerfile pour `dbt-build` et `synthetic-gen`.
- G10 : e-mails d'alerte et noms d'astreinte à fournir par l'utilisateur.

## Risques ouverts
- R1 : licence Amazon Reviews 2023 non précisée ; usage interne uniquement.
- R2 : ODbL ; l'attribution est spécifiée mais le rapport n'existe pas encore.
- R3 : rapprochement produit Amazon ↔ OBF de 0,26 % ; les analyses croisées se font au niveau marque.
- R5 : les avis Amazon s'arrêtent en sept. 2023 ; les ventes sont générées sur une autre période.
- L'ID technique du projet GCP n'est pas vérifié ; `terraform plan` n'a jamais été exécuté.
