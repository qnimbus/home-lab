\set ON_ERROR_STOP on
BEGIN;
DELETE FROM workload_containers
WHERE workload_kind = 'Job'
  AND last_seen < timezone('UTC', now()) - interval '2 hours';
DELETE FROM runtime_package_use r
WHERE r.workload_kind = 'Job'
  AND NOT EXISTS (
    SELECT 1
    FROM workload_containers wc
    WHERE wc.cluster_id = r.cluster_id
      AND wc.pod_namespace = r.pod_namespace
      AND wc.workload_kind = r.workload_kind
      AND wc.workload_name = r.workload_name
  );
COMMIT;
