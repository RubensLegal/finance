class AddExcludeFromAiToAccounts < ActiveRecord::Migration[8.1]
  def change
    add_column :accounts, :exclude_from_ai, :boolean, default: false, null: false
  end
end
