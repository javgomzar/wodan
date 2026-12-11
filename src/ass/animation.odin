package ass

import "core:log"
import "core:math"
import "core:math/linalg"
import "core:container/pool"


Joint_Pose :: struct {
    translation:  [3]f32,
    rotation:     quaternion128,
    scale:        [3]f32,
}

Joint_ID :: distinct i32

Joint :: struct {
    id:           Joint_ID,
    name:         string,
    parent:       Joint_ID,
    inverse_bind: matrix[4, 4]f32,
    rest_pose:    matrix[4, 4]f32,
    local_pose:   Joint_Pose,
}

Skeleton :: struct {
    id:               ID,
    root_joint:       Joint_ID,
    joints:           []Joint,
    global_transform: matrix[4, 4]f32,
    link:             ^Skeleton,
}

Animation_Target :: enum {
    Translation,
    Rotation,
    Scale,
    Weights,
}

Animation_Interpolation :: enum {
    Linear,
    Step,
    CubicSpline,
}

Animation_Channel :: struct {
    joint:         Joint_ID,
    target:        Animation_Target,
    interpolation: Animation_Interpolation,
    min_time:      f32,
    max_time:      f32,
    input:         []f32,
    output:        []f32,
}

Animation :: struct {
    skeleton: ID,
    duration: f32,
    channels: []Animation_Channel,
}

Animator_Loop :: enum {
    Repeat,
    Stop,
    Accumulate,
}

Animator :: struct {
    time:      f32,
    animation: ^Asset,
    skeleton:  ^Skeleton,
    loop:      Animator_Loop,
    indices:   []int,
    poses:     []Joint_Pose,
    transform: [][16]f32,
    active:    bool,
}

start_animator :: proc(
    manager: ^Manager,
    animator: ^Animator,
    skeleton_id: ID,
    animation_id: ID,
    loop: Animator_Loop = .Repeat
) {
    animator.time = 0
    animator.animation = manager.registry[animation_id]
    animator.skeleton = get_asset(manager, skeleton_id, Skeleton)
    animator.loop = loop
    if len(animator.indices) > 0 {
        delete(animator.indices)
    }
    animator.indices = make([]int, len(animator.animation.data.(Animation).channels))
    if len(animator.poses) > 0 {
        delete(animator.poses)
    }
    animator.poses = make([]Joint_Pose, len(animator.skeleton.joints))
    for &pose in animator.poses {
        pose.translation = 0
        pose.rotation = 1
        pose.scale = 1
    }
    animator.transform = make([][16]f32, len(animator.skeleton.joints))
    animator.active = true
}

update_animator :: proc(animator: ^Animator, dt: f32) {
    animation := &animator.animation.data.(Animation)
    if animator.active {
        animator.time += dt
        if animator.time > animation.duration {
            switch animator.loop {
                case .Stop:
                    animator.time = animation.duration
                case .Repeat, .Accumulate:
                    animator.time = math.mod(animator.time, animation.duration)
            }
        }
    }

    // Clean previous poses
    for &pose in animator.poses {
        pose.translation = 0
        pose.rotation = 1
        pose.scale = 1
    }
    
    for &channel, index in animation.channels {
        current_index := &animator.indices[index]
        interpolation_mode := channel.interpolation
        clamp_start := animator.time <= channel.min_time
        clamp_end := animator.time >= channel.max_time
        if !(clamp_start || clamp_end) {
            last_time := channel.input[current_index^]
            for animator.time <= last_time {
                current_index^ -= 1
                last_time = channel.input[current_index^]
            }
            if current_index^ >= len(channel.input) - 1 {
                clamp_end = true
            }
            else {
                next_time := channel.input[current_index^ + 1]
                for animator.time >= next_time {
                    current_index^ += 1
                    last_time = channel.input[current_index^]
                    next_time = channel.input[current_index^ + 1]
                }
            }
        }
        if clamp_start || clamp_end {
            interpolation_mode = .Step
            current_index^ = clamp_end ? len(channel.input) - 1 : 0
        }
        last_index := current_index^

        // Compute interpolation
        value := [4]f32{}
        last_value := [4]f32{}
        components := channel.target == .Rotation ? 4 : 3
        last_output := channel.output[components*last_index:components*(last_index+1)]
        for i in 0..<components {
            last_value[i] = last_output[i]
        }

        switch interpolation_mode {
            case .Step:
                value = last_value
            case .Linear:
                last_time := channel.input[last_index]
                next_time := channel.input[last_index+1]
                t := (animator.time - last_time) / (next_time - last_time)
                next_value := [4]f32{}
                next_output := channel.output[components*(last_index+1):components*(last_index+2)]
                for i in 0..<components {
                    next_value[i] = next_output[i]
                }

                if channel.target == .Rotation {
                    last_rotation := quaternion(x=last_value[0], y=last_value[1], z=last_value[2], w=last_value[3])

                    next_rotation := quaternion(x=next_value[0], y=next_value[1], z=next_value[2], w=next_value[3])
                    slerp_rotation := linalg.quaternion_slerp(last_rotation, next_rotation, t)
                    value = {slerp_rotation.x, slerp_rotation.y, slerp_rotation.z, slerp_rotation.w}
                }
                else {
                    value = (1 - t) * last_value + t * next_value
                }
            case .CubicSpline:
                log.fatal("Not implemented")
            case:
                log.fatal("Invalid animation interpolation mode", channel.interpolation)
        }
    
        pose := &animator.poses[channel.joint]
        switch channel.target {
            case .Translation:
                pose.translation = value.xyz
            case .Rotation:
                pose.rotation = quaternion(x = value[0], y = value[1], z = value[2], w = value[3])
            case .Scale:
                pose.scale = value.xyz
            case .Weights:
                log.fatal("Not implemented.")
            case:
                log.fatal("Invalid channel target", channel.target)
        }
    }

    // Output matrices
    for bone, index in animator.skeleton.joints {
        parent_transform: matrix[4, 4]f32 = 1
        parent_id := bone.parent
        for parent_id != -1 {
            parent := animator.skeleton.joints[parent_id]
            parent_pose := animator.poses[parent_id]
            parent_transform = linalg.matrix4_from_trs_f32(
                parent_pose.translation, 
                parent_pose.rotation, 
                parent_pose.scale
            ) * parent_transform
            parent_id = parent.parent
        }
        parent_transform = animator.skeleton.global_transform * parent_transform
        pose := animator.poses[index]
        pose_matrix := linalg.matrix4_from_trs_f32(pose.translation, pose.rotation, pose.scale)
        output := linalg.transpose(parent_transform * pose_matrix * linalg.transpose(bone.inverse_bind))
        animator.transform[index] = transmute([16]f32)output
    }
}
