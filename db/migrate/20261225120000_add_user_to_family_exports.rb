class AddUserToFamilyExports < ActiveRecord::Migration[8.1]
  def change
    add_reference :family_exports, :user, type: :uuid, null: true, foreign_key: { on_delete: :nullify }
  end
end
