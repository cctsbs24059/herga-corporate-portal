class CreateEnterpriseSecurityIncidents < ActiveRecord::Migration[8.1]
  def change
    create_table :cyber_incidents do |t|
      t.string :incident_number, null: false
      t.string :title, null: false
      t.text :description, null: false
      t.string :category, null: false
      t.string :severity, null: false
      t.string :status, null: false, default: "Reported"
      t.text :business_impact, null: false

      t.references :registered_by, null: false,
        foreign_key: { to_table: :users }

      t.references :owner, null: false,
        foreign_key: { to_table: :users }

      t.references :closed_by,
        foreign_key: { to_table: :users }

      t.datetime :detected_at, null: false
      t.datetime :reported_at, null: false
      t.datetime :closed_at
      t.timestamps
    end

    add_index :cyber_incidents,
      :incident_number, unique: true

    add_index :cyber_incidents, [ :status, :severity ]

    add_check_constraint :cyber_incidents,
      "severity IN ('Low','Medium','High','Critical')",
      name: "cyber_incident_severity"

    add_check_constraint :cyber_incidents,
      "status IN ('Reported','Triaged','Investigating'," \
      "'Contained','Eradicated','Recovered','UnderReview','Closed')",
      name: "cyber_incident_status"

    add_check_constraint :cyber_incidents,
      "detected_at <= reported_at",
      name: "cyber_incident_chronology"

    add_check_constraint :cyber_incidents,
      "(status = 'Closed' AND closed_at IS NOT NULL " \
      "AND closed_by_id IS NOT NULL " \
      "AND closed_by_id <> owner_id " \
      "AND closed_by_id <> registered_by_id) OR " \
      "(status <> 'Closed' AND closed_at IS NULL " \
      "AND closed_by_id IS NULL)",
      name: "cyber_incident_independent_closure"

    create_table :cyber_incident_events do |t|
      t.references :cyber_incident, null: false,
        foreign_key: true

      t.references :actor, null: false,
        foreign_key: { to_table: :users }

      t.string :action, null: false
      t.string :previous_status
      t.string :new_status
      t.text :rationale, null: false
      t.datetime :occurred_at, null: false
      t.timestamps
    end

    create_table :cyber_incident_evidences do |t|
      t.references :cyber_incident, null: false,
        foreign_key: true

      t.references :recorded_by, null: false,
        foreign_key: { to_table: :users }

      t.string :category, null: false
      t.string :title, null: false
      t.text :content, null: false
      t.string :content_sha256, null: false
      t.datetime :recorded_at, null: false
      t.timestamps
    end

    create_table :cyber_incident_links do |t|
      t.references :cyber_incident, null: false,
        foreign_key: true

      t.references :target, polymorphic: true,
        null: false

      t.references :linked_by, null: false,
        foreign_key: { to_table: :users }

      t.text :rationale, null: false
      t.timestamps
    end

    add_index :cyber_incident_links,
      [ :cyber_incident_id, :target_type, :target_id ],
      unique: true, name: "idx_cyber_incident_unique_link"

    add_check_constraint :cyber_incident_links,
      "target_type IN ('CmdbConfigurationItem'," \
      "'CyberFinding','ItsmTicket','ChangeRequest','GrcRisk')",
      name: "cyber_incident_link_type"
  end
end
