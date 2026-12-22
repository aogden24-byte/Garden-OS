"""'Garden actions' to-do list: the ordered What to Do Next plan. Checking an item off completes it in Garden OS."""
from __future__ import annotations

from homeassistant.components.todo import TodoItem, TodoItemStatus, TodoListEntity, TodoListEntityFeature

from .entities import GardenEntity


async def async_setup_entry(hass, entry, async_add):
    async_add([GardenActions(entry.runtime_data)])


class GardenActions(GardenEntity, TodoListEntity):
    _attr_supported_features = TodoListEntityFeature.UPDATE_TODO_ITEM | TodoListEntityFeature.SET_DESCRIPTION_ON_ITEM
    _attr_icon = "mdi:sprout"

    def __init__(self, hub):
        super().__init__(hub, "actions", "Garden actions")

    @property
    def todo_items(self):
        items = []
        for a in self.hub.view["actions"]:
            prefix = f"{a['order']}. " if a.get("order") else ""
            items.append(TodoItem(uid=a["id"], summary=prefix + a["title"],
                                  status=TodoItemStatus.COMPLETED if a["done"] else TodoItemStatus.NEEDS_ACTION,
                                  description=f"{a['phase_title']} — {a['detail']}" + (f" (due: {a['due']})" if a.get("due") else "")))
        return items

    async def async_update_todo_item(self, item: TodoItem) -> None:
        action = "complete_action" if item.status == TodoItemStatus.COMPLETED else "uncomplete_action"
        await self.hub.async_call(action, {"id": item.uid})
