class AddEnableRowSecurityToBackupRoutines < ActiveRecord::Migration[8.1]
  def change
    add_column :backup_routines, :enable_row_security, :boolean, default: false, null: false
  end
end
