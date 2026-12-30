class CreateDirectoryConfigurationAudits < ActiveRecord::Migration[8.1]
  def change
    create_table :directory_configuration_audits do |t|
      t.references :directory_forest, null: false, foreign_key: true
      t.bigint :actor_id, null: false
      t.string :action_name, null: false
      t.jsonb :changeset, null: false, default: {}
      t.timestamps
    end
  end
end
