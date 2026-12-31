# 03 — Découpage en tâches

Règle commune : **aucun `terraform apply`, déploiement, création de ressource payante ni changement d'IAM réel**
sans accord explicite de l'utilisateur sur la tâche parente RIH-2. Le travail se fait dans ce dépôt et en local
(échantillon All_Beauty + JSONL OBF ; BigQuery émulé par DuckDB ou `dbt compile` si aucun projet GCP n'est autorisé).

| # | Tâche | Responsable | Entrées | Fichiers attendus | Critères d'acceptation |
| --- | --- | --- | --- | --- | --- |
| T1 | Ingestion + générateurs + modèles dbt | Senior Data Engineer | docs 01/02 | `ingestion/amazon/`, `ingestion/obf/`, `synthetic_gen/`, `dbt/` (bronze→silver→gold), `docs/data-model.md` | Ingestion idempotente (re-run = pas de doublon) ; générateur déterministe (même graine = même sortie) avec colonnes de provenance ; modèles gold §5 avec tests dbt (§7) ; `dbt build` vert sur échantillon local ; jointure barcode reproduisant ~0,26 % sur All_Beauty. |
| T2 | IaC + CI/CD + monitoring | DataOps Engineer | docs 02 §2,§6,§7,§9 | `infra/terraform/` (modules projets, GCS, BQ datasets, SA, WIF, Cloud Run Jobs, Workflows, Scheduler, budgets, alertes, policy tags), `infra/environments/{dev,test,prod}`, `azure-pipelines.yml` | `terraform validate` + `fmt` + `tflint`/`checkov` verts ; aucune clé de SA ; IAM moindre privilège conforme §6 ; pipeline CI : lint/test/plan sur PR, apply sur approbation manuelle. |
| T3 | SLO, runbooks replay/rollback | Data Reliability Engineer | docs 02 §8, sorties T1/T2 | `docs/reliability/slo.md`, `docs/reliability/runbook-replay.md`, `docs/reliability/runbook-rollback.md`, `docs/reliability/alerting.md` | SLO chiffrés ; procédure de replay par `ingest_date` testée sur échantillon local ; rollback image + dbt + time travel décrit pas à pas ; alertes mappées aux SLO. |
| T4 | KPI + modèle Power BI | Senior Data Analyst | docs 02 §5, modèle gold T1 | `bi/kpi-catalog.md`, `bi/powerbi-model.md` (tables, relations, DAX), `bi/report-spec.md` | KPI couvrant les 7 besoins (produits/marques/catégories, satisfaction, tendances, ventes, stocks, prix/promo, données fiables) avec formule et table source ; attribution ODbL et mention « données générées » prévues dans les rapports. |
| T5 | Plan de test + verdict | Quality Control Engineer | Sorties T1–T4 | `qa/test-plan.md`, `qa/test-report.md` | Tests exécutés et résultats consignés ; verdict PASS/FAIL par tâche. |

Dépendances : T1, T2 en parallèle ; T3 après T1+T2 ; T4 après T1 (peut démarrer sur le design) ; T5 après T1–T4.
