package game

import "core:log"
import "core:math/linalg"
import "../ass"
import "../common"


ID :: distinct i64

Tag :: enum u64 {
    Render,
    Movable,
    Animated,
    Character,
}

Tags :: bit_set[Tag]

Handle :: struct {
    index:      u32,
    generation: u32,
}

Gender :: enum {
    None,
    Male,
    Female,
}

Race :: enum {
    None,
    Human,
    Elf,
    Orc,
}

Entity :: struct {
    handle:        Handle,
    parent:        Handle,
    name:          string,
    tags:          Tags,
    position:      [3]f32,
    rotation:      quaternion128,
    scale:         [3]f32,
    velocity:      [3]f32,
    animator:      ass.Animator,
    gender:        Gender,
    race:          Race,
    hair_color:    [3]f32,
    eye_color:     [3]f32,
    eyebrow_color: [3]f32,
}

MAX_ENTITIES :: 256

Entity_Manager :: struct {
    entities:   [MAX_ENTITIES]Entity,
    occupied:   [MAX_ENTITIES]bool,
    first_free: u32,
}

initialize_entity_manager :: proc(asset_manager: ^ass.Manager, manager: ^Entity_Manager) {
    manager.first_free = 1

    // Male
    male := create_entity(manager)
    male.name = "Male"
    male.gender = .Male
    male.race = .Human
    male.tags = { .Render, .Animated, .Character }
    male.eyebrow_color = {1, 0, 1}
    ass.start_animator(asset_manager, &male.animator, ass.ass_id("Dance_Loop"), ass.ass_id("Human_Male.glb.skeleton_21"))

    // Female
    female := create_entity(manager)
    female.name = "Female"
    female.gender = .Female
    female.race = .Human
    female.tags = { .Render, .Animated, .Character }
    female.position = {2, 0, 0}
    //ass.start_animator(asset_manager, &female.animator, ass.ass_id("A_TPose"))
}

create_entity :: proc(manager: ^Entity_Manager) -> ^Entity {
    assert(!manager.occupied[manager.first_free])
    result := &manager.entities[manager.first_free]
    result.handle.index = manager.first_free
    manager.occupied[manager.first_free] = true

    // Default values
    result.position = 0
    result.velocity = 0
    result.rotation = 1
    result.scale = 1
    result.parent = {0, 0}

    for manager.occupied[manager.first_free] {
        // Search first free slot
        manager.first_free += 1
    }
    return result
}

get_entity :: proc(manager: ^Entity_Manager, handle: Handle) -> ^Entity {
    if manager.occupied[handle.index] {
        result := &manager.entities[handle.index]
        if result.handle.generation > handle.generation {
            log.error("Entity with handle", handle, "has been eliminated.")
            return nil
        }
        return result
    }
    log.error("Handle", handle, "corresponds to an empty slot.")
    return nil
}

release_entity :: proc(manager: ^Entity_Manager, handle: Handle) -> bool {
    entity := get_entity(manager, handle)
    if entity == nil || entity.handle.generation > handle.generation || !manager.occupied[handle.index] do return false
    manager.occupied[handle.index] = false
    entity.handle.generation += 1
    if handle.index < manager.first_free {
        manager.first_free = handle.index
    }
    return true
}

update_entities :: proc(memory: ^Game_Memory) {
    timer := common.start_timer(.Update_Entities)
    defer common.end_timer(timer)

    manager := &memory.entity_manager

    for i in 0..<MAX_ENTITIES {
        if !manager.occupied[i] {
            continue
        }

        entity := &manager.entities[i]

        if .Render in entity.tags {
            if .Character in entity.tags {
                animator := .Animated in entity.tags ? &entity.animator : nil
    
                body: ^ass.Mesh
                eyebrows: ^ass.Mesh
                eyes: ^ass.Mesh
                switch entity.gender {
                    case .None:
                    case .Male:
                        body = ass.get_asset(&memory.asset_manager, ass.ass_id("Human_Male_Body"), ass.Mesh)
                        eyebrows = ass.get_asset(&memory.asset_manager, ass.ass_id("Human_Male_Eyebrows"), ass.Mesh)
                        eyes = ass.get_asset(&memory.asset_manager, ass.ass_id("Human_Male_Eyes"), ass.Mesh)
                    case .Female:
                        body = ass.get_asset(&memory.asset_manager, ass.ass_id("Human_Female_Body"), ass.Mesh)
                        eyebrows = ass.get_asset(&memory.asset_manager, ass.ass_id("Human_Female_Eyebrows"), ass.Mesh)
                        eyes = ass.get_asset(&memory.asset_manager, ass.ass_id("Human_Female_Eyes"), ass.Mesh)
                    case:
                        log.fatal("Invalid gender for character entity.")
                }
                if body != nil {
                    push_mesh(
                        &memory.render_group,
                        body,
                        .Mesh,
                        translation = entity.position,
                        rotation = entity.rotation,
                        scale = entity.scale,
                        animator = animator,
                    )
                }
                if eyebrows != nil {
                    push_mesh(
                        &memory.render_group,
                        eyebrows,
                        .Mesh,
                        translation = entity.position,
                        rotation = entity.rotation,
                        scale = entity.scale,
                        animator = animator,
                        color = {entity.eyebrow_color.x, entity.eyebrow_color.y, entity.eyebrow_color.z, 1}
                    )
                }
                if eyes != nil {
                    push_mesh(
                        &memory.render_group,
                        eyes,
                        .Mesh,
                        translation = entity.position,
                        rotation = entity.rotation,
                        scale = entity.scale,
                        animator = animator,
                    )
                }
            }
        }

        if .Animated in entity.tags {
            ass.update_animator(&entity.animator, memory.delta_time)
        }
    }
}
