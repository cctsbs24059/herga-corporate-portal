
class AddDirectoryDomainToConfigurationAudits < ActiveRecord::Migration[8.1]
  def change
    add_reference :directory_configuration_audits, :directory_domain, null: true, foreign_key: true
  end
end
