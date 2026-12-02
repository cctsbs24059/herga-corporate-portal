namespace :infrastructure_database_classification do
  desc "Reconcile Windows Internal Database service classification"
  task reconcile: :environment do
    abort "Development environment required" unless Rails.env.development?

    InfrastructureServiceInstance.transaction do
      InfrastructureServices::Catalogue.install!

      sql_type = InfrastructureServiceType.find_by!(
        code: "sql_server"
      )

      wid_type = InfrastructureServiceType.find_by!(
        code: "windows_internal_database"
      )

      keys = %w[
        mssql$microsoft##wid
        mssql$microsoft##ssee
      ]

      before_count = InfrastructureServiceInstance.count

      records = InfrastructureServiceInstance.where(
        infrastructure_service_type: sql_type
      ).where(
        "LOWER(instance_key) IN (?)", keys
      ).order(:id).lock.to_a

      existing_wid = InfrastructureServiceInstance.where(
        infrastructure_service_type: wid_type
      ).count

      unless records.size + existing_wid == 7
        raise "Unexpected WID population"
      end

      changed = 0

      records.each do |record|
        collision = InfrastructureServiceInstance.exists?(
          infrastructure_asset_id: record.infrastructure_asset_id,
          infrastructure_service_type_id: wid_type.id,
          instance_key: record.instance_key
        )

        raise "Classification collision: #{record.id}" if collision

        record.update!(
          infrastructure_service_type: wid_type
        )

        changed += 1

        puts [
          record.id,
          record.infrastructure_asset.fqdn,
          record.instance_key,
          record.status,
          "RECLASSIFIED"
        ].join(" | ")
      end

      wid_count = InfrastructureServiceInstance.where(
        infrastructure_service_type: wid_type
      ).count

      sql_count = InfrastructureServiceInstance.where(
        infrastructure_service_type: sql_type
      ).count

      raise "Unexpected WID count" unless wid_count == 7
      raise "Unexpected SQL Server count" unless sql_count.zero?

      unless InfrastructureServiceInstance.count == before_count
        raise "Service population changed"
      end

      unless InfrastructureServiceType.count == 26
        raise "Unexpected catalogue population"
      end

      puts
      puts "Service instances reclassified: #{changed}"
      puts "Windows Internal Database: #{wid_count}"
      puts "Conventional SQL Server: #{sql_count}"
      puts "Service types: #{InfrastructureServiceType.count}"
      puts "Service instances: #{InfrastructureServiceInstance.count}"
      puts "DATABASE CLASSIFICATION: PASS"
    end
  end
end
